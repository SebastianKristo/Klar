import Foundation
import CoreServices

// Only queue file events here. Never read file contents on the FSEvents queue.
final class GuardInbox: @unchecked Sendable {
    private let lock=NSLock()
    private var pending=[String:TimeInterval]()
    private var lost=false
    func push(_ path:String, now:TimeInterval=ProcessInfo.processInfo.systemUptime) {
        lock.lock();defer{lock.unlock()}
        if pending.count>=4096 && pending[path]==nil {lost=true;return}
        pending[path]=now
    }
    func overflow(){lock.lock();lost=true;lock.unlock()}
    func take(now:TimeInterval=ProcessInfo.processInfo.systemUptime)->([String],Bool) {
        lock.lock();defer{lock.unlock()}
        let batch=Array(pending.lazy.filter{now-$0.value>=2}.prefix(48).map(\.key))
        for key in batch {pending.removeValue(forKey:key)}
        return (batch,lost)
    }
}

final class LiveGuard {
    let inbox=GuardInbox()
    private let stream:FSEventStreamRef
    init?(_ roots:[String]) {
        var context=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(inbox).toOpaque(),retain:{ p in
            _=Unmanaged<GuardInbox>.fromOpaque(p!).retain();return p
        },release:{p in Unmanaged<GuardInbox>.fromOpaque(p!).release()},copyDescription:nil)
        let options=FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagIgnoreSelf)
        guard let s=FSEventStreamCreate(nil,{ _,opaque,n,raw,flags,_ in
            guard let opaque else{return}
            let inbox=Unmanaged<GuardInbox>.fromOpaque(opaque).takeUnretainedValue()
            let paths=Unmanaged<NSArray>.fromOpaque(raw).takeUnretainedValue()
            for i in 0..<n {
                let f=Int(flags[i])
                if f & (kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagKernelDropped | kFSEventStreamEventFlagUserDropped) != 0 {inbox.overflow()}
                guard f & kFSEventStreamEventFlagItemIsFile != 0,
                      f & (kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemModified | kFSEventStreamEventFlagItemRenamed | kFSEventStreamEventFlagItemChangeOwner | kFSEventStreamEventFlagItemInodeMetaMod) != 0,
                      let path=paths[i] as? String else{continue}
                inbox.push(path)
            }
        }, &context,roots as CFArray,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.5,options) else{return nil}
        FSEventStreamSetDispatchQueue(s,DispatchQueue(label:"no.local.klar.file-events",qos:.utility))
        guard FSEventStreamStart(s) else{FSEventStreamInvalidate(s);FSEventStreamRelease(s);return nil}
        stream=s
    }
    deinit {FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}
}
