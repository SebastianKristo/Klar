import Foundation
import CoreServices

// Only queue file events here. Never read file contents on the FSEvents queue.
final class GuardInbox: @unchecked Sendable {
    let allEvents:Bool
    private let delay:@Sendable (String)->Double
    init(allEvents:Bool=false,delay:@escaping @Sendable (String)->Double={_ in 2}){
        self.allEvents=allEvents;self.delay=delay
    }
    // A single buffered signal closes the gap between checking the queue
    // and parking the consumer. File names stay in the bounded dictionary.
    private let signal=AsyncStream<Void>.makeStream(bufferingPolicy:.bufferingNewest(1))
    var wakeups:AsyncStream<Void> { signal.stream }
    func wake(){signal.continuation.yield(())}
    func waitMillis(_ count:Int,_ failures:UInt32)->UInt32 {
        lock.lock();defer{lock.unlock()}
        let now=ProcessInfo.processInfo.systemUptime
        let due=UInt64(ceil(max(0,(pending.values.min() ?? now)-now)*1000))
        return klar_guard_wait(UInt32(count),failures,UInt32(pending.count),due)
    }
    private let lock=NSLock()
    func drain()->([String],Bool){
        lock.lock();defer{lock.unlock()}
        let result=(Array(pending.keys),lost)
        pending.removeAll();first.removeAll()
        lost=false
        return result
    }
    private var pending=[String:TimeInterval]()
    private var first=[String:UInt64]()
    private var lost=false
    func push(_ path:String, now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        lock.lock();defer{lock.unlock()}
        if pending.count>=4096 && pending[path]==nil {lost=true;return}
        if pending.isEmpty {wake()}
        let ms=UInt64(now*1000)
        let start=first[path] ?? ms
        first[path]=start
        pending[path]=Double(klar_guard_deadline(start,ms,UInt32((delay(path)*1000).rounded())))/1000
    }
    func overflow(){lock.lock();lost=true;lock.unlock();wake()}
    func take(now:TimeInterval=ProcessInfo.processInfo.systemUptime)->([String],Bool) {
        lock.lock();defer{lock.unlock()}
        guard !pending.isEmpty else{return ([],lost)}
        let snapshot=Array(pending)
        let deadlines=snapshot.map(\.value)
        var indices=[UInt32](repeating:0,count:48)
        let count=klar_due_batch(deadlines,deadlines.count,now,&indices,48)
        let batch=indices.prefix(count).map{snapshot[Int($0)].key}
        for key in batch {pending.removeValue(forKey:key);first.removeValue(forKey:key)}
        return (batch,lost)
    }
}

final class LiveGuard {
    let inbox:GuardInbox
    private let stream:FSEventStreamRef
    func changes()->([String],Bool){
        FSEventStreamFlushSync(stream)
        return inbox.drain()
    }
    init?(_ roots:[String],allEvents:Bool=false,shared:GuardInbox?=nil,delay:@escaping @Sendable (String)->Double={_ in 2}) {
        inbox=shared ?? GuardInbox(allEvents:allEvents,delay:delay)
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(inbox).toOpaque(),retain:{ p in
            _=Unmanaged<GuardInbox>.fromOpaque(p!).retain();return p
        },release:{p in Unmanaged<GuardInbox>.fromOpaque(p!).release()},copyDescription:nil)
        let options=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | (allEvents ? 0 : kFSEventStreamCreateFlagIgnoreSelf))
        guard let s=FSEventStreamCreate(nil,{ _,opaque,n,raw,flags,_ in
            guard let opaque else{return}
            let inbox=Unmanaged<GuardInbox>.fromOpaque(opaque).takeUnretainedValue()
            let paths=Unmanaged<NSArray>.fromOpaque(raw).takeUnretainedValue()
            for i in 0..<n {
                let f=Int(flags[i])
                if f & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped) != 0 {inbox.overflow()}
                if inbox.allEvents {
                    if let path=paths[i] as? String {inbox.push(path)} else {inbox.overflow()}
                    continue
                }
                if f & kFSEventStreamEventFlagItemIsDir != 0,
                   f & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed) != 0,
                   let path=paths[i] as? String {
                    inbox.push(path)
                    continue
                }
                guard f & kFSEventStreamEventFlagItemIsFile != 0,
                      f & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemChangeOwner | kFSEventStreamEventFlagItemXattrMod | kFSEventStreamEventFlagItemInodeMetaMod) != 0,
                      let path=paths[i] as? String else{continue}
                inbox.push(path)
            }
        }, &context,roots as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.2,options) else{return nil}
        FSEventStreamSetDispatchQueue(s,DispatchQueue(label:"no.local.klar.file-events",qos:.utility))
        guard FSEventStreamStart(s) else{FSEventStreamInvalidate(s);FSEventStreamRelease(s);return nil}
        stream=s
    }
    deinit {FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}
}

// The cache is advisory for Smart Care only. No malware decisions or deletion
// permissions are derived from it. A manual protection scan always verifies.
final class RecentSignatures: @unchecked Sendable {
    static let shared=RecentSignatures(["/Applications",NSHomeDirectory()+"/Applications"])
    private let lock=NSLock()
    private let roots:[String]
    private var stream:LiveGuard?
    private var valid=Set<String>()
    private var expires=Date.distantPast
    init(_ roots:[String]){self.roots=roots}
    private func invalidate(){
        guard let stream else{valid.removeAll();return}
        let (events,lost)=stream.changes()
        if lost || events.count>256 {valid.removeAll();return}
        for path in events {
            let key=path.precomposedStringWithCanonicalMapping.lowercased()
            if !roots.contains(where:{key.hasPrefix($0.precomposedStringWithCanonicalMapping.lowercased()+"/")}) {
                valid.removeAll();return
            }
            valid=valid.filter{item in
                let app=item.precomposedStringWithCanonicalMapping.lowercased()
                return key != app && !key.hasPrefix(app+"/") && !app.hasPrefix(key+"/")
            }
        }
    }
    // Held until end() so parallel scans cannot consume each other's events.
    func begin(_ incremental:Bool)->Set<String>{
        lock.lock()
        if !incremental || Date()>=expires {
            valid.removeAll()
            stream=LiveGuard(roots,allEvents:true)
            expires=Date().addingTimeInterval(300)
            let deadline=expires
            DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+300){[weak self] in
                guard let self else{return}
                self.lock.lock();defer{self.lock.unlock()}
                if self.expires==deadline {self.stream=nil;self.valid.removeAll()}
            }
        }
        invalidate()
        return valid
    }
    func end(_ paths:[String]){
        defer{lock.unlock()}
        for path in paths {
            let url=URL(fileURLWithPath:path)
            if url.resolvingSymlinksInPath().path==url.standardizedFileURL.path {valid.insert(path)}
        }
        invalidate()
    }
}

// Called on a utility worker, never in the FSEvents callback. Do not
// descend through symlinks, cloud placeholders or nested mount points.
extension GuardInbox {
    func expand(_ url:URL) throws {
        let path=url.path
        guard path.utf8CString.withUnsafeBytes({klar_guard_entry($0.bindMemory(to:UInt8.self).baseAddress,$0.count-1,0,1)})==32,
              url.resolvingSymlinksInPath().path==url.standardizedFileURL.path else{return}
        let keys:Set<URLResourceKey>=[.isDirectoryKey,.isSymbolicLinkKey,.isUbiquitousItemKey,.isVolumeKey]
        let info=try url.resourceValues(forKeys:keys)
        guard info.isDirectory==true,info.isSymbolicLink != true,info.isUbiquitousItem != true,info.isVolume != true else{return}
        var error:Error?
        guard let entries=FileManager.default.enumerator(at:url,includingPropertiesForKeys:nil,options:[.skipsSubdirectoryDescendants],errorHandler:{_,e in error=e;return false}) else{throw CocoaError(.fileReadUnknown)}
        for case let child as URL in entries {
            if Task.isCancelled {return}
            push(child.path)
        }
        if let error {throw error}
    }
}
