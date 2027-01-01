import Foundation
import Darwin

// Each worker owns one engine and one volatile cache. It exits on pipe EOF.
// Serialise requests, including the download watcher, to keep replies separate.
final class ResidentAV: @unchecked Sendable {
    static let shared = ResidentAV()
    // A manual directory scan may take minutes. File events must not queue behind it.
    static let live = ResidentAV()
    // Separate lock: UI reads must never queue behind a scan. Track the
    // process itself so that a loan between live and manual scans is free.
    private static let statusLock = NSLock()
    private enum Phase:UInt32 {case loading, compiling, ready}
    private static var engines = [ObjectIdentifier:Phase]()
    static var loadStatus:String {
        statusLock.withLock {
            if engines.values.contains(.ready) { return "Motor lastet" }
            if engines.values.contains(.compiling) { return "Kompilerer signaturer …" }
            return engines.isEmpty ? "Motor ikke lastet" : "Laster virusdatabase …"
        }
    }
    private static func observe(_ p:Process, _ reader:FileHandle) {
        let key=ObjectIdentifier(p)
        statusLock.withLock { engines[key] = .loading }
        p.terminationHandler={ _ in
            statusLock.withLock { engines[key]=nil }
        }
        DispatchQueue.global(qos:.utility).async {
            var line=[UInt8]()
            line.reserveCapacity(33)
            var bytes=[UInt8](repeating:0,count:4096)
            while true {
                let n=bytes.withUnsafeMutableBytes {Darwin.read(reader.fileDescriptor,$0.baseAddress,$0.count)}
                if n<0 && errno==EINTR {continue}
                guard n>0 else {break}
                for byte in bytes.prefix(n) {
                    if byte==10 {
                        if !line.isEmpty && line.count<=32 {
                            statusLock.withLock {
                                guard let phase=engines[key] else{return}
                                engines[key]=Phase(rawValue:klar_av_phase(phase.rawValue,line,line.count))
                            }
                        }
                        line.removeAll(keepingCapacity:true)
                    } else if line.count<33 {
                        line.append(byte)
                    }
                }
            }
        }
    }
    // A simultaneous app launch and monitor start used to let both
    // preparations acquire opposite locks and both abandon preloading.
    private static let preparation = NSLock()
    private let lock = NSLock()
    private var worker: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var idle: DispatchWorkItem?
    private var generation = 0
    struct Result {
        var files = 0, cached = 0, skipped = 0, links = 0
        var findings = [Entry]()
        var summary: String {
            var text = "ClamAV • \(files) skannet • \(cached) gjenbrukt • \(findings.count) funn"
            if links>0 {text+=" • \(links) symbolske lenker utelatt"}
            return skipped > 0 ? text+" • \(skipped) ufullstendige" : text
        }
        var local: LocalResult {
            LocalResult(status: skipped > 0 ? 2 : findings.isEmpty ? 0 : 1,
                        output: ([summary]+findings.map { $0.url.path+": "+$0.detail+" FOUND" }).joined(separator:"\n"))
        }
    }
    private func stop() {
        try? input?.close()
        if let worker, worker.isRunning { worker.terminate() }
        try? output?.close()
        worker=nil; input=nil; output=nil
    }
    private func start(borrow:Bool=true) throws {
        if worker?.isRunning == true { return }
        stop()
        // Borrow only an idle live engine. Transfer its pipes as a unit;
        // the next event can immediately launch a separate worker.
        if borrow {
            let donor=self === Self.shared ? Self.live : Self.shared
            if donor.lock.try() {
                defer {donor.lock.unlock()}
                if donor.worker?.isRunning==true,let reader=donor.output,let writer=donor.input {
                    donor.idle?.cancel()
                    donor.generation+=1
                    worker=donor.worker;input=writer;output=reader
                    donor.worker=nil;donor.input=nil;donor.output=nil
                    return
                }
            }
        }
        guard let tool=Utility.binary("clamscan"), let exe=Bundle.main.executableURL else {return}
        let base=URL(fileURLWithPath:tool).deletingLastPathComponent().deletingLastPathComponent().path
        let p=Process(), toWorker=Pipe(), fromWorker=Pipe()
        p.executableURL=exe.deletingLastPathComponent().appendingPathComponent("KlarAV")
        p.qualityOfService = borrow && self === Self.shared ? .userInitiated : .default
        p.arguments=(borrow && self === Self.shared) ? [base,"--foreground"] : [base]
        p.environment=["CVD_CERTS_DIR":base+"/etc/clamav/certs","PATH":"/usr/bin:/bin"]
        p.standardInput=toWorker; p.standardOutput=fromWorker; let diagnostics=Pipe()
        p.standardError=diagnostics
        p.environment?["KLAR_READY_SIGNAL"]="1"
        Self.observe(p,diagnostics.fileHandleForReading)
        do {try p.run()} catch {
            Self.statusLock.withLock {Self.engines[ObjectIdentifier(p)]=nil}
            try? diagnostics.fileHandleForWriting.close()
            throw error
        }
        worker=p; input=toWorker.fileHandleForWriting; output=fromWorker.fileHandleForReading
        _ = fcntl(toWorker.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
    }
    // The child loads signatures before its first stdin read. Do not enqueue
    // a dummy scan or hold the request lock during database compilation.
    func prepare() {
        // Manual Smart Care is on demand under memory pressure. Live
        // protection and explicit requests never use this speculative gate.
        let monitoring=self === Self.live || UserDefaults.standard.bool(forKey:"watch")
        guard klar_av_preload(klar_av_mac_pressure(),monitoring ? 1:0)==1 else{return}
        guard Self.preparation.try() else {return}
        defer {Self.preparation.unlock()}
        guard lock.try() else {return}
        defer {lock.unlock()}
        guard worker?.isRunning != true else {return}
        let donor=self === Self.shared ? Self.live : Self.shared
        guard donor.lock.try() else {return}
        defer {donor.lock.unlock()}
        guard donor.worker?.isRunning != true else {return}
        idle?.cancel()
        generation+=1
        do {try start(borrow:false);scheduleStop()} catch {stop()}
    }
    private func scheduleStop(since:TimeInterval=ProcessInfo.processInfo.systemUptime, after:UInt32=60) {
        let id=generation
        let timer=DispatchWorkItem { [weak self] in
            guard let self else{return}
            self.lock.lock();defer{self.lock.unlock()}
            guard id==self.generation, self.worker?.isRunning==true else {return}
            let pressure=klar_av_mac_pressure()
            let prefs=UserDefaults.standard
            let enabled=prefs.bool(forKey:"watch")
            let age=UInt64(max(0,ProcessInfo.processInfo.systemUptime-since))
            guard let worker=self.worker else {return}
            let delay=Self.statusLock.withLock {
                klar_av_retention(age,pressure,enabled ? 1:0,self === Self.live ? 1:0,
                    UInt32(Self.engines.count),Self.engines[ObjectIdentifier(worker)] == .ready ? 1:0)
            }
            if delay==0 {self.stop()} else {self.scheduleStop(since:since,after:delay)}
        }
        idle=timer
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+Double(after),execute:timer)
    }
    private func convert(_ input:[UInt8],decode:Bool)->[UInt8]? {
        var output=[UInt8](repeating:0,count:decode ? input.count/2 : input.count*2)
        let capacity=output.count
        guard klar_av_hex(input,input.count,&output,capacity,decode) else{return nil}
        return output
    }
    private func decode(_ s:Substring)->String? {
        guard let bytes=convert(Array(s.utf8),decode:true) else{return nil}
        return String(bytes:bytes,encoding:.utf8)
    }
    // The empty worker request checks the database generation and handles
    // RELOAD through the same retry path as a normal scan. It never represents
    // a user scan and cannot acknowledge pending file events.
    static func refreshAfterUpdate() -> Bool {
        guard let reply=shared.request([],{}) else {return false}
        return reply.files==0 && reply.cached==0 && reply.skipped==0 &&
            reply.links==0 && reply.findings.isEmpty
    }
    func scan(_ paths:[URL], during:()->Void = {})->Result? {
        guard !paths.isEmpty else{return nil}
        return request(paths,during)
    }
    private func request(_ paths:[URL], _ during:()->Void)->Result? {
        while !lock.lock(before:Date(timeIntervalSinceNow:0.2)){if Task.isCancelled{return nil}}
        defer{lock.unlock()}
        idle?.cancel(); generation+=1
        defer { scheduleStop() }
        var request=Data()
        for path in paths {
            guard let bytes=convert(Array(path.path.utf8),decode:false) else{return nil}
            if !request.isEmpty { request.append(32) }
            request.append(contentsOf:bytes)
        }
        request.append(10)
        do {
            for attempt in 0...1 {
                try start()
                guard let input,let output else{break}
                try input.write(contentsOf:request)
                if attempt==0 {during()}
                var data=Data(),result=Result()
                var descriptor=pollfd(fd:output.fileDescriptor,events:Int16(POLLIN),revents:0)
                var buffer=[UInt8](repeating:0,count:65536)
                readLoop: while !Task.isCancelled {
                    let ready=poll(&descriptor,1,200)
                    if ready==0 || (ready<0 && errno==EINTR){continue}
                    guard ready>0 else{break}
                    // A persistent pipe stays open between requests. Read only the
                    // bytes already available, never wait for a full buffer or EOF.
                    let n=buffer.withUnsafeMutableBytes{Darwin.read(descriptor.fd,$0.baseAddress,$0.count)}
                    if n<0 && errno==EINTR {continue}
                    guard n>0 else{break}
                    data.append(contentsOf:buffer.prefix(n))
                    while let end=data.firstIndex(of:10) {
                        let line=String(decoding:data[..<end],as:UTF8.self)
                        data.removeSubrange(...end)
                        if line=="RELOAD" {stop();break readLoop}
                        let fields=line.split(separator:" ")
                        if (4...5).contains(fields.count),fields[0]=="D",let n=Int(fields[1]),let hits=Int(fields[2]),let errors=Int(fields[3]),n>=result.findings.count,hits>=0,errors>=0 {
                            if fields.count==5 {
                                guard let count=Int(fields[4]),count>=0 else{throw CocoaError(.fileReadCorruptFile)}
                                result.links=count
                            }
                            result.files=n;result.cached=hits
                            if self === Self.live {
                                let outcome=klar_live_outcome(UInt64(paths.count),UInt64(n),UInt64(hits),UInt64(errors),UInt64(result.links),UInt64(result.findings.count))
                                result.skipped=Int(klar_live_incomplete(UInt64(paths.count),UInt64(n),UInt64(hits),UInt64(errors),UInt64(result.links)))
                                if outcome & 4 != 0 {result.skipped=max(result.skipped,1)}
                            } else {result.skipped=errors}
                            return result
                        }
                        guard fields.count==3,fields[0]=="F",let path=decode(fields[1]),let name=decode(fields[2]),paths.contains(where:{path==$0.path || path.hasPrefix($0.path+"/")}) else{throw CocoaError(.fileReadCorruptFile)}
                        result.findings.append(Entry(URL(fileURLWithPath:path),"ClamAV-funn",0,name))
                    }
                }
                let reload=worker==nil
                stop()
                if !reload || Task.isCancelled {break}
            }
        }catch{stop()}
        return nil
    }
}
