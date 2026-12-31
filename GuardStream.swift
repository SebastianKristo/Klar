import Foundation
import CoreServices

// Only queue file events here. Never read file contents on the FSEvents queue.
final class GuardInbox: @unchecked Sendable {
    let allEvents:Bool
    private let delay:@Sendable (String)->Double
    init(allEvents:Bool=false,delay:@escaping @Sendable (String)->Double={_ in 2}){
        self.allEvents=allEvents;self.delay=delay
    }
    private let lock=NSLock()
    func drain()->([String],Bool){
        lock.lock();defer{lock.unlock()}
        let result=(Array(pending.keys),lost)
        pending.removeAll()
        lost=false
        return result
    }
    private var pending=[String:TimeInterval]()
    private var lost=false
    func push(_ path:String, now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        lock.lock();defer{lock.unlock()}
        if pending.count>=4096 && pending[path]==nil {lost=true;return}
        pending[path]=now+delay(path)
    }
    func overflow(){lock.lock();lost=true;lock.unlock()}
    func take(now:TimeInterval=ProcessInfo.processInfo.systemUptime)->([String],Bool) {
        lock.lock();defer{lock.unlock()}
        guard !pending.isEmpty else{return ([],lost)}
        let snapshot=Array(pending)
        let deadlines=snapshot.map(\.value)
        var indices=[UInt32](repeating:0,count:48)
        let count=klar_due_batch(deadlines,deadlines.count,now,&indices,48)
        let batch=indices.prefix(count).map{snapshot[Int($0)].key}
        for key in batch {pending.removeValue(forKey:key)}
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
