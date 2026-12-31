import Foundation
@main struct UpdateCheck {
    static func main() async throws {
        let folder=ProcessInfo.processInfo.environment["KLAR_TEST_FEED"] ?? URL(fileURLWithPath:FileManager.default.currentDirectoryPath).deletingLastPathComponent().path
        let data=try await KlarRelease.read(folder,"Klar-Mac.json")
        let release=try KlarRelease.validate(data)
        let altered=String(decoding:data,as:UTF8.self).replacingOccurrences(of:release.version,with:"99.99.99")
        precondition((try? KlarRelease.validate(Data(altered.utf8))) == nil)
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:temp)}
        try Data([1]).write(to:temp.appendingPathComponent("Klar-Mac.zip"))
        let fake=try? await release.prepare(temp.path)
        precondition(fake == nil)
        let app=try await release.prepare(folder)
        try FileManager.default.removeItem(at:app.deletingLastPathComponent())
        print("Mac OK",release.version)
    }
}
