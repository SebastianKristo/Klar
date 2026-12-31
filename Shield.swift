import SwiftUI
import ServiceManagement

enum Shield {
    static var available:Bool {Utility.binary("clamscan") != nil}
    static var version:String {
        guard let tool=Utility.binary("clamscan") else{return "ClamAV mangler"}
        let parts=command(tool,["--version"]).trimmingCharacters(in:.whitespacesAndNewlines).split(separator:"/")
        guard parts.count>=2 else{return "Mangler virusdatabase"}
        return "\(parts[0])  ·  Database \(parts[1])"
    }
    static func inspect(_ folder:URL, duringScan:()->Void = {}, progress:(String)->Void)->(String,[Entry]){
        guard let bin=Utility.binary("clamscan") else{duringScan();return ("ClamAV mangler",[])}
        var ran=false
        progress("ClamAV • "+folder.lastPathComponent)
        if let report=ResidentAV.shared.scan([folder],during:{
            ran=true;duringScan()
            progress("ClamAV • "+folder.lastPathComponent)
        }) {
            return (report.summary,report.findings)
        }
        if Task.isCancelled {return ("Avbrutt",[])}
        let task=Process(),pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:bin)
        task.arguments=["--recursive","--exclude-dir=[.]Klar-Karantene$","--infected","--follow-dir-symlinks=0","--follow-file-symlinks=0",folder.path]
        task.standardOutput=pipe;task.standardError=pipe;task.standardInput=FileHandle.nullDevice
        progress("ClamAV • "+folder.lastPathComponent)
        do {try task.run()} catch {if !ran {duringScan()};return (error.localizedDescription,[])}
        let state=Collector()
        let drain=DispatchGroup()
        drain.enter()
        DispatchQueue.global(qos:.utility).async {
            state.data=pipe.fileHandleForReading.readDataToEndOfFile()
            drain.leave()
        }
        // Run app signature checks while the separate ClamAV process reads Downloads.
        if !ran {duringScan()}
        if task.isRunning {progress("ClamAV • "+folder.lastPathComponent)}
        while task.isRunning {
            if Task.isCancelled {task.terminate();break}
            Thread.sleep(forTimeInterval:0.12)
        }
        task.waitUntilExit();drain.wait()
        return parse(String(decoding:state.data,as:UTF8.self),status:task.terminationStatus,folder:folder)
    }
    private final class Collector:@unchecked Sendable {var data=Data()}
    static func parse(_ output:String,status:Int32,folder:URL)->(String,[Entry]){
        let lines=output.components(separatedBy:"\n")
        let found=lines.compactMap{line -> Entry? in
            guard line.hasSuffix(" FOUND"),let split=line.range(of:": ",options:.backwards) else{return nil}
            let path=String(line[..<split.lowerBound])
            let url=URL(fileURLWithPath:path).standardizedFileURL
            guard url.path.hasPrefix(folder.standardizedFileURL.path+"/") else{return nil}
            return Entry(url,"ClamAV-funn",0,String(line[split.upperBound...].dropLast(6)))
        }
        let n=lines.first{$0.hasPrefix("Scanned files:")}.flatMap{Int($0.filter(\.isNumber))} ?? 0
        let errors=lines.contains{$0.hasPrefix("Total errors:") || $0.hasSuffix(" ERROR")}
        var summary="ClamAV • \(n) skannet • \(found.count) funn"
        if status>1 || status<0 || errors || (status==1 && found.isEmpty) || n==0 {summary+=" • ufullstendig kontroll"}
        return (summary,found)
    }
}
@MainActor extension Model {
    func configureWatch(_ on:Bool){
        monitor?.cancel()
        monitor=nil
        watchStatus=on ? "Starter kontroll …":"Nedlastingskontroll av"
        if on {
            Task.detached(priority:.utility){ResidentAV.live.prepare()}
            let broad=UserDefaults.standard.bool(forKey:"watchVolume")
            monitor=Task {if broad {await watchVolume()} else {await watchDownloads()}}
        }
    }
}
struct StartupOption:View {
    @State var active=SMAppService.mainApp.status == .enabled
    @State var error=""
    var body:some View {
        Toggle("Åpne Klar ved innlogging",isOn:Binding(get:{active},set:{on in
            do {
                if on {try SMAppService.mainApp.register()} else {try SMAppService.mainApp.unregister()}
                error=SMAppService.mainApp.status == .requiresApproval ? "Godkjenn i Systeminnstillinger → Påloggingsobjekter.":""
            } catch let e {error=e.localizedDescription}
            active=SMAppService.mainApp.status == .enabled
        }))
        if !error.isEmpty {Text(error).font(.caption).foregroundStyle(.orange)}
    }
}
struct ScanSweep:View {
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        if !reduced {
            TimelineView(.animation(minimumInterval:1/30)){t in
                let phase=t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:2.6)/2.6
                let y=cos(phase*2*Double.pi)
                ZStack{
                    Capsule().fill(.white.opacity(0.43)).frame(height:7).blur(radius:5)
                    Capsule().fill(LinearGradient(colors:[.clear,.white,.white,.clear],startPoint:.leading,endPoint:.trailing)).frame(height:1.5)
                }.frame(width:250).offset(y:y*104).opacity(1-y*y*0.84)
            }.allowsHitTesting(false)
        }
    }
}
