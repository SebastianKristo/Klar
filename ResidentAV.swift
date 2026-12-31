import Foundation
import Darwin

// Each worker owns one engine and one volatile cache. It exits on pipe EOF.
// Serialise requests, including the download watcher, to keep replies separate.
final class ResidentAV: @unchecked Sendable {
    static let shared = ResidentAV()
    // A manual directory scan may take minutes. File events must not queue behind it.
    static let live = ResidentAV()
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
        p.arguments=(borrow && self === Self.shared) ? [base,"--foreground"] : [base]
        p.environment=["CVD_CERTS_DIR":base+"/etc/clamav/certs","PATH":"/usr/bin:/bin"]
        p.standardInput=toWorker; p.standardOutput=fromWorker; p.standardError=FileHandle.nullDevice
        try p.run()
        worker=p; input=toWorker.fileHandleForWriting; output=fromWorker.fileHandleForReading
        _ = fcntl(toWorker.fileHandleForWriting.fileDescriptor,F_SETNOSIGPIPE,1)
    }
    // The child loads signatures before its first stdin read. Do not enqueue
    // a dummy scan or hold the request lock during database compilation.
    func prepare() {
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
            var level:Int32=0
            var size=MemoryLayout<Int32>.size
            let valid=sysctlbyname("kern.memorystatus_vm_pressure_level",&level,&size,nil,0)==0
            let pressure:UInt32 = valid && level==1 ? 0 : valid && level==4 ? 2 : 1
            let prefs=UserDefaults.standard
            let enabled=prefs.bool(forKey:"checkFiles") || prefs.bool(forKey:"watch")
            let age=UInt64(max(0,ProcessInfo.processInfo.systemUptime-since))
            let delay=klar_av_idle_seconds(age,pressure,enabled ? 1:0)
            if delay==0 {self.stop()} else {self.scheduleStop(since:since,after:delay)}
        }
        idle=timer
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+Double(after),execute:timer)
    }
    private func decode(_ s:Substring)->String? {
        let a=Array(s.utf8)
        guard a.count%2==0 else{return nil}
        var bytes=[UInt8]()
        for i in stride(from:0,to:a.count,by:2) {
            guard let b=UInt8(String(decoding:a[i...i+1],as:UTF8.self),radix:16) else{return nil}
            bytes.append(b)
        }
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
        let request=Data((paths.map{$0.path.utf8.map{String(format:"%02x",$0)}.joined()}.joined(separator:" ")+"\n").utf8)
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
                                result.skipped=Int(klar_live_incomplete(UInt64(paths.count),UInt64(n),UInt64(hits),UInt64(errors),UInt64(result.links)))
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
