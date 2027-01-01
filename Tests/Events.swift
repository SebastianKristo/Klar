import Foundation
@main struct EventsTest {
    static func main() throws {
        let parked=GuardInbox()
        precondition(parked.waitMillis(0,0)==0)
        // File arrives after the empty check, before the consumer awaits.
        parked.push("wake")
        let done=DispatchSemaphore(value:0)
        Task.detached {
            var wakes=parked.wakeups.makeAsyncIterator()
            guard await wakes.next() != nil else { return }
            precondition(parked.waitMillis(0,0)>0)
            done.signal()
        }
        precondition(done.wait(timeout:.now()+3) == .success)
        let urgent=GuardInbox(delay:{$0=="script" ? 0.35:2})
        urgent.push("doc",now:0)
        urgent.push("script",now:1)
        precondition(urgent.take(now:1.5).0==["script"])
        precondition(urgent.take(now:2).0==["doc"])
        let noisy=GuardInbox()
        for i in 0...10 {noisy.push("stream",now:Double(i))}
        precondition(noisy.take(now:10).0==["stream"])
        let q=GuardInbox()
        q.push("a",now:1);q.push("a",now:2)
        precondition(q.take(now:3).0.isEmpty && q.take(now:4).0==["a"])
        for i in 0...4096 {q.push(String(i),now:1)}
        var seen=Set<String>()
        while true {
            let (batch,overflow)=q.take(now:4)
            precondition(overflow && batch.count<=48)
            if batch.isEmpty {break}
            for path in batch { precondition(seen.insert(path).inserted) }
        }
        precondition(seen.count==4096 && !seen.contains("4096"))
        let dir=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let sub=dir.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at:sub,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let inbox=GuardInbox()
        let link=dir.appendingPathComponent("alias")
        try FileManager.default.createSymbolicLink(at:link,withDestinationURL:sub)
        try Data([1,2]).write(to:sub.appendingPathComponent("child.exe"))
        try inbox.expand(link)
        precondition(inbox.drain().0.isEmpty)
        try inbox.expand(dir)
        precondition(Set(inbox.drain().0)==Set([link.path,sub.path]))
        try inbox.expand(sub)
        precondition(inbox.drain().0==[sub.appendingPathComponent("child.exe").path])
        let cache=RecentSignatures([dir.path])
        precondition(cache.begin(true).isEmpty)
        cache.end([sub.path])
        precondition(cache.begin(true).contains(sub.path))
        cache.end([])
        let stream=LiveGuard([dir.path])!
        defer{withExtendedLifetime(stream){}}
        let file=sub.appendingPathComponent("test.pdf.command")
        Thread.sleep(forTimeInterval:1);let writer=Process()
        writer.executableURL=URL(fileURLWithPath:"/usr/bin/touch");writer.arguments=[file.path]
        try writer.run();writer.waitUntilExit()
        for _ in 0..<50 {
            if stream.inbox.take().0.contains(file.path){
                precondition(cache.begin(true).isEmpty)
                cache.end([sub.path])
                precondition(cache.begin(false).isEmpty)
                cache.end([])
                print("OK: nested file, debounce, overflow, invalidation, forced verification");return}
            Thread.sleep(forTimeInterval:0.2)
        }
        print("File event missing");exit(1)
    }
}
