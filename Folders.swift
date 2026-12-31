import SwiftUI
struct WatchFolders:View {
    @ObservedObject var m:Model
    @AppStorage("watch") var active=false
    @AppStorage("watchVolume") var broad=false
    @AppStorage("watchAllWrites") var allWrites=false
    @AppStorage("watchExternal") var external=false
    @State var folders=UserDefaults.standard.stringArray(forKey:"watchFolders") ?? []
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle("Utvid filkontrollen til startdisken",isOn:$broad).disabled(!active).onChange(of:broad){if active {m.configureWatch(true)}}
            if broad {
                Toggle("Inkluder tilkoblede lokale disker",isOn:$external).disabled(!active).onChange(of:external){if active {m.configureWatch(true)}}
                Toggle("Alle filtyper på overvåkede disker",isOn:$allWrites).disabled(!active).onChange(of:allWrites){if active {m.configureWatch(true)}}
                Text("Kontrollerer tilgjengelige lokale filer etter lagring mens Klar kjører. Kan øke strømforbruket. Blokkerer ikke kjøring.").font(.caption)
            }
            if !broad || !allWrites {Text(broad ? "Sjekker nye og endrede programmer, skript, dokumenter og arkiver etter skriving. Valgte mapper og Nedlastinger inkluderer undermapper. Blokkerer ikke åpning." : "Nedlastinger er alltid med. Bare filer direkte i mappene sjekkes.").font(.caption)}
            if active {Text(m.watchStatus).font(.caption).foregroundStyle(.secondary)}
            ForEach(folders,id:\.self){path in
                HStack{Text(path).lineLimit(1).truncationMode(.middle);Spacer();Button("Fjern"){folders.removeAll{$0==path};save()}}
            }
            Button("Legg til mappe …"){
                let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true;p.allowsMultipleSelection=true
                if p.runModal() == .OK {
                    let paths=p.urls.map{$0.resolvingSymlinksInPath().path}
                    folders=Set(folders+paths).subtracting([home.appendingPathComponent("Downloads").path]).sorted()
                    save()
                }
            }
        }
    }
    func save(){
        UserDefaults.standard.set(folders,forKey:"watchFolders")
        if active {m.configureWatch(true)}
    }
}
struct CloudRoots:View {
    @ObservedObject var m:Model
    @State private var roots=[URL]()
    var body:some View {
        VStack(alignment:.leading,spacing:6){
            if roots.isEmpty {Text("Ingen lokale skymapper funnet.").opacity(0.75)}
            ForEach(roots.prefix(4),id:\.self){u in
                HStack {
                    Button{m.cloudSelection=u}label:{
                        HStack(spacing:13){
                            Image(systemName:m.cloudSelection==u ? "largecircle.fill.circle":"circle").font(.title3)
                            Image(nsImage:NSWorkspace.shared.icon(forFile:u.path)).resizable().frame(width:26,height:26)
                            VStack(alignment:.leading){
                                Text(u.lastPathComponent=="com~apple~CloudDocs" ? "iCloud Drive":u.lastPathComponent).fontWeight(.semibold)
                                Text(u.deletingLastPathComponent().path).font(.caption).opacity(0.72)
                            }.lineLimit(1).truncationMode(.middle)
                            Spacer()
                        }.contentShape(Rectangle())
                    }
                    Button{reveal(u)}label:{Image(systemName:"ellipsis").padding(7)}.help("Vis i Finder")
                }.buttonStyle(.plain).padding(.horizontal,14).frame(height:53).frost(14).help(u.path)
            }
            Button{
                let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true
                if p.runModal() == .OK,let url=p.url {
                    roots.removeAll{$0==url};roots.insert(url,at:0);m.cloudSelection=url
                }
            }label:{Label("Legg til skymappe",systemImage:"plus.circle.fill")}.buttonStyle(FrostButton()).padding(.top,10)
        }.task {
            let found=await Task.detached {
                let icloud=home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
                return (Scanner().list(home.appendingPathComponent("Library/CloudStorage"))+[icloud]).filter{(try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory)==true}.sorted{$0.lastPathComponent<$1.lastPathComponent}
            }.value
            guard !Task.isCancelled else{return}
            roots=found
            if let selected=m.cloudSelection {roots.removeAll{$0==selected};roots.insert(selected,at:0)}
            m.cloudSelection=roots.first
        }
    }
}
