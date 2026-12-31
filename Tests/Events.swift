import Foundation
@main struct EventsTest {
    static func main() throws {
        let q=GuardInbox()
        q.push("a",now:1);q.push("a",now:2)
        precondition(q.take(now:3).0.isEmpty && q.take(now:4).0==["a"])
        for i in 0...4096 {q.push(String(i),now:1)}
        precondition(q.take(now:4).1)
        let dir=URL(fileURLWithPath:FileManager.default.currentDirectoryPath).resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let sub=dir.appendingPathComponent("nested")
        try FileManager.default.createDirectory(at:sub,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let stream=LiveGuard([dir.path])!
        defer{withExtendedLifetime(stream){}}
        let file=sub.appendingPathComponent("test.pdf.command")
        Thread.sleep(forTimeInterval:1);let writer=Process()
        writer.executableURL=URL(fileURLWithPath:"/usr/bin/touch");writer.arguments=[file.path]
        try writer.run();writer.waitUntilExit()
        for _ in 0..<50 {
            if stream.inbox.take().0.contains(file.path){print("OK: nested file, debounce, overflow");return}
            Thread.sleep(forTimeInterval:0.2)
        }
        print("File event missing");exit(1)
    }
}
