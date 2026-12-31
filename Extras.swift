import SwiftUI
func uniqueRoots(_ urls:[URL])->[URL] {
    var kept=[URL]()
    for u in urls.map({$0.resolvingSymlinksInPath().standardizedFileURL}).sorted(by:{$0.path.count<$1.path.count}) {
        if !kept.contains(where:{$0.path=="/" || u.path==$0.path || u.path.hasPrefix($0.path+"/")}) {kept.append(u)}
    }
    return kept
}
func freeDisk()->Int64 {((try? fm.attributesOfFileSystem(forPath:home.path))?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0}
extension Scanner {
    func browserData(){
        let profiles=[("Chrome","Google/Chrome"),("Edge","Microsoft Edge"),("Brave","BraveSoftware/Brave-Browser")]
        for (browser,dir) in profiles {
            guard let bid=BrowserReview.apps.first(where:{$0.0==browser})?.1,let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bid) else {continue}
            let base=home.appendingPathComponent("Library/Application Support/"+dir)
            for profile in list(base) where profile.lastPathComponent=="Default" || profile.lastPathComponent.hasPrefix("Profile ") {
                if Task.isCancelled{return}
                for name in ["Code Cache","GPUCache","DawnGraphiteCache","DawnWebGPUCache","GrShaderCache"] {
                    let cache=profile.appendingPathComponent(name)
                    if fm.fileExists(atPath:cache.path) {rows.append(Entry(cache,"Nettleserbuffer",size(cache),browser+" • "+profile.lastPathComponent+" • lukk nettleseren først",true,owner:app))}
                }
            }
        }
        rows.sort{$0.size>$1.size}
    }
    func extraCaches(){
        for rel in [".npm/_cacache",".gradle/caches/modules-2/files-2.1",".cargo/registry/cache","Library/Developer/Xcode/DocumentationCache","Library/Developer/CoreSimulator/Caches"] {
            if Task.isCancelled{return}
            let u=home.appendingPathComponent(rel)
            if fm.fileExists(atPath:u.path) {rows.append(Entry(u,"Verktøybuffer",size(u),rel+" • kan kreve ny nedlasting",true))}
        }
        let safari=home.appendingPathComponent("Library/Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari")
        if fm.fileExists(atPath:safari.path){rows.append(Entry(safari,"Nettleserbuffer",size(safari),"Safari",true))}
    }
    func inspectAgents(){
        for u in list(home.appendingPathComponent("Library/LaunchAgents")) {
            if Task.isCancelled{return}
            guard u.pathExtension=="plist",(try? u.resourceValues(forKeys:[.isSymbolicLinkKey]))?.isSymbolicLink==false,
                  let data=try? Data(contentsOf:u),let plist=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
                  let exec=plist["Program"] as? String ?? (plist["ProgramArguments"] as? [String])?.first else{
                rows.append(Entry(u,"Kontroller oppstart",0,"Kunne ikke lese programsti"));continue
            }
            let path=URL(fileURLWithPath:exec).resolvingSymlinksInPath().path
            let review = !exec.hasPrefix("/") || !fm.isExecutableFile(atPath:path) || ["/private/tmp/","/private/var/folders/",home.path+"/Downloads/"].contains(where:{path.hasPrefix($0)})
            rows.append(Entry(u,review ? "Kontroller oppstart":"Brukeragenter",0,(review ? "Midlertidig eller ukjent programsti • ":"")+exec))
        }
    }
}
struct ExtraTools:View {
    @ObservedObject var m:Model
    @State var guide=false
    @State var snapshots=false
    var body:some View {
        HStack{
            VaultButton()
            Button("Tilganger"){guide=true}.sheet(isPresented:$guide){Guide()}
            Button("Time Machine"){snapshots=true}.sheet(isPresented:$snapshots){Snapshots()}
            SettingsLink{Label("Daglig virussøk",systemImage:"calendar")}
        }.controlSize(.large)
    }
}
struct Snapshots:View {
    @Environment(\.dismiss) var dismiss
    @State var entries=[String]()
    @State var info="Henter oversikt …"
    var body:some View {
        VStack(alignment:.leading,spacing:15) {
            Text("Lokale øyeblikksbilder").font(.title.bold())
            Text(info)
            List(entries,id:\.self){Text($0).textSelection(.enabled)}
            HStack{
                Button("Time Machine-innstillinger"){openLink("x-apple.systempreferences:com.apple.Time-Machine-Settings.extension")}
                Spacer();Button("Ferdig"){dismiss()}
            }
        }.padding(22).frame(width:560,height:370).task{
            let result=await Task.detached{LocalResult.run("/usr/bin/tmutil",["listlocalsnapshots","/"])}.value
            entries=result.output.components(separatedBy:"\n").filter{$0.hasPrefix("com.apple.")}.sorted(by:>)
            info=result.status==0 ? "Fant \\(entries.count) på startdisken. Nyeste øverst.":result.output
        }
    }
}
struct VolumeRow:View {
    let disk:URL
    let stats:KlarCapacity
    @State var ask=false
    @State var error=""
    var body:some View {
        VStack(alignment:.leading){
            HStack {
                Button(disk.lastPathComponent){NSWorkspace.shared.open(disk)}
                Spacer()
                if stats.total>0 {Text(bytes(stats.free)+" ledig").font(.caption.monospacedDigit())}
                Button{ask=true}label:{Image(systemName:"eject.fill")}.help("Løs ut")
            }
            if stats.total>0 {
                ProgressView(value:stats.fraction).tint(stats.deficit>0 ? .orange:.mint)
                Text(bytes(stats.used)+" av "+bytes(stats.total)+" i bruk").font(.caption).opacity(0.75)
            }
            if !error.isEmpty {Text(error).font(.caption)}
        }.padding(13).background(.white.opacity(0.08),in:RoundedRectangle(cornerRadius:14)).confirmationDialog("Løse ut "+disk.lastPathComponent+"?",isPresented:$ask,titleVisibility:.visible){
            Button("Løs ut"){do {try NSWorkspace.shared.unmountAndEjectDevice(at:disk)}catch let e {error=e.localizedDescription}}
        }message:{Text("Lukk åpne filer på enheten først. Andre volumer på samme enhet kan bli koblet fra.")}
    }
}
struct ThermalHistory:View {
    let levels:[Int]
    var body:some View {
        HStack(spacing:3){
            Text("Varme • "+["Normal","Lett","Høy","Kritisk"][min(3,levels.last ?? 0)]).font(.caption)
            Spacer()
            ForEach(Array(levels.suffix(25).enumerated()),id:\.offset){_,level in
                Capsule().fill([Color.mint,.yellow,.orange,.red][min(3,level)]).frame(width:4,height:CGFloat(5+level*4))
            }
        }.frame(height:18).help("macOS sin varmebelastning de siste 50 sekundene mens menyen er åpen")
    }
}
