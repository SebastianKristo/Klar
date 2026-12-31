import Foundation
@main struct ScanTime {
    static func main() {
        for _ in 1...(CommandLine.arguments.count==1 ? 2 : 1) {
        let scanner = Scanner()
        let path = CommandLine.arguments.dropFirst().first
        let root = path.map { URL(fileURLWithPath:$0) } ?? home.appendingPathComponent("Downloads")
        scanner.check = path == nil
        let start = ProcessInfo.processInfo.systemUptime
        scanner.run(path == nil ? .smart : .files,root,100000000,180) { area, _ in
            print("start",area.title,ProcessInfo.processInfo.systemUptime-start)
            fflush(stdout)
        }
        let elapsed = ProcessInfo.processInfo.systemUptime-start
        print("seconds",elapsed,"rows",scanner.rows.count,"skipped",scanner.skipped,"passes",scanner.filePasses)
        print("signatures",scanner.rows.filter{$0.group=="Gyldig signatur"}.count,"reused",scanner.rows.filter{$0.group=="Tidligere kontrollert"}.count)
        print("duplicates",scanner.rows.filter{$0.group=="Duplikater"}.count,scanner.antivirus)
        if path != nil { print("file bytes",scanner.rows.filter{$0.group=="Andre filer"}.reduce(Int64(0)){$0+$1.size}) }
        }
    }
}
