import SwiftUI

struct LocalResult:Sendable {
    var status:Int32
    var output:String
    static func run(_ path:String,_ args:[String])->LocalResult {
        let p=Process(), pipe=Pipe()
        p.executableURL=URL(fileURLWithPath:path);p.arguments=args
        if path.hasSuffix("/freshclam") || path.hasSuffix("/clamscan") {
            let certs=URL(fileURLWithPath:path).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("etc/clamav/certs").path
            if fm.fileExists(atPath:certs+"/clamav.crt"){var env=ProcessInfo.processInfo.environment;env["CVD_CERTS_DIR"]=certs;p.environment=env}
        }
        p.standardInput=FileHandle.nullDevice;p.standardOutput=pipe;p.standardError=pipe
        do {try p.run()} catch {return LocalResult(status:-1,output:error.localizedDescription)}
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return LocalResult(status:p.terminationStatus,output:String(decoding:data,as:UTF8.self))
    }
}
struct Catalog:Decodable {
    struct Cask:Decodable,Identifiable {
        let name:String,installed_versions:[String],current_version:String
        var formula:Bool?
        var id:String{(formula==true ? "formula/":"cask/")+name}
        var valid:Bool {name.range(of:"^[a-z0-9][a-z0-9+@._-]*$",options:.regularExpression) != nil}
    }
    let casks:[Cask]
    let formulae:[Cask]?
    static func parse(_ text:String)->[Cask]? {
        guard let start=text.firstIndex(of:"{"),let end=text.lastIndex(of:"}"),end>=start else{return nil}
        guard let catalog=try? JSONDecoder().decode(Self.self,from:Data(text[start...end].utf8)) else{return nil}
        let tools=(catalog.formulae ?? []).map{item in var t=item;t.formula=true;return t}
        return (catalog.casks+tools).filter(\.valid)
    }
}
enum Utility:String,CaseIterable,Identifiable {
    case antivirus="Søk med ClamAV",definitions="Oppdater virusdatabase",updates="Appoppdateringer",system="macOS-oppdateringer",disk="Kontroller disk",snapshot="Opprett øyeblikksbilde",index="Spotlight-status",dns="Tøm DNS-buffer"
    var id:String {rawValue}
    var symbol:String {
        switch self {
        case .antivirus,.definitions:return "shield.lefthalf.filled"
        case .updates,.system:return "arrow.triangle.2.circlepath"
        case .disk:return "internaldrive"
        case .snapshot:return "clock.arrow.circlepath"
        case .index:return "magnifyingglass"
        case .dns:return "network"
        }
    }
    static func binary(_ name:String)->String? {
        ["/opt/homebrew/bin/","/usr/local/bin/"].map{$0+name}.first{fm.isExecutableFile(atPath:$0)}
    }
    func run(_ path:String)->LocalResult {
        switch self {
        case .antivirus,.definitions:
            guard let bin=Self.binary(self == .antivirus ? "clamscan":"freshclam") else{return LocalResult(status:-1,output:"ClamAV mangler. Installer og konfigurer ClamAV med FreshClam før skanning. Ingen viruskontroll ble utført.")}
            if self == .antivirus,let r=ResidentAV.shared.scan([URL(fileURLWithPath:path)]) {return r.local}
            return LocalResult.run(bin,self == .antivirus ? ["--recursive","--infected","--follow-dir-symlinks=0","--follow-file-symlinks=0",path]:[])
        case .updates:
            guard let brew=Self.binary("brew") else{return LocalResult(status:-1,output:"Homebrew ble ikke funnet.")}
            return LocalResult.run(brew,["outdated","--json=v2"])
        case .system:return LocalResult.run("/usr/sbin/softwareupdate",["--list"])
        case .disk:return LocalResult.run("/usr/sbin/diskutil",["verifyVolume","/"])
        case .snapshot:return LocalResult.run("/usr/bin/tmutil",["localsnapshot"])
        case .index:return LocalResult.run("/usr/bin/mdutil",["-a","-s"])
        case .dns:return LocalResult.run("/usr/bin/osascript",["-e","do shell script \"/usr/bin/dscacheutil -flushcache && /usr/bin/killall -HUP mDNSResponder\" with administrator privileges"])
        }
    }
}
struct Maintenance:View {
    @ObservedObject var m:Model
    @State var job:Utility?
    @State var pending:Utility?
    @State var casks=[Catalog.Cask]()
    @State var chosen:Catalog.Cask?
    @State var path=""
    @State var report=""
    @State var showing=false
    var body:some View {
        LazyVGrid(columns:[GridItem(.adaptive(minimum:195))]){
            ForEach(Utility.allCases){u in
                Button{
                    if u == .antivirus {
                        let p=NSOpenPanel();p.canChooseFiles=true;p.canChooseDirectories=true
                        guard p.runModal() == .OK,let url=p.url else{return}
                        path=url.path
                    }
                    if [.snapshot,.dns,.definitions,.disk].contains(u){pending=u} else {run(u)}
                }label:{
                    Label(u.rawValue,systemImage:u.symbol).frame(maxWidth:.infinity,alignment:.leading).padding(13)
                        .background(.white.opacity(0.1),in:RoundedRectangle(cornerRadius:12))
                }.buttonStyle(.plain)
            }
        }.confirmationDialog(pending?.rawValue ?? "",isPresented:Binding(get:{pending != nil},set:{if !$0 {pending=nil}}),titleVisibility:.visible){
            if let u=pending {Button("Fortsett"){run(u)}}
        }message:{Text(pending == .dns ? "macOS vil be om administratorgodkjenning. Nettverksoppslag kan bli avbrutt.":pending == .snapshot ? "Time Machine bruker lokal diskplass.":pending == .disk ? "Diskkontroll kan gjøre Macen treg mens den pågår.":"FreshClam henter oppdateringer fra nettet.")}
        .sheet(isPresented:$showing){
            VStack(alignment:.leading,spacing:16){
                if let job {HStack{ProgressView().controlSize(.small);Text(job.rawValue+" …")}}
                ScrollView{
                    Text(report).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    ForEach(casks){item in
                        HStack{
                            Text(item.name).bold();Text(item.formula==true ? "Verktøy":"App").font(.caption)
                            Spacer()
                            Text(item.installed_versions.joined(separator:", ")+" → "+item.current_version)
                            Button("Oppdater"){chosen=item}
                        }.padding(.vertical,6)
                    }
                }
                HStack{Link("ClamAV-oppsett",destination:URL(string:"https://docs.clamav.net/manual/Usage/Configuration.html")!);Spacer();Button("Ferdig"){showing=false}.disabled(job != nil)}
            }.padding(24).frame(width:580,height:395).interactiveDismissDisabled(job != nil)
            .confirmationDialog("Oppdater "+(chosen?.name ?? "")+" via Homebrew?",isPresented:Binding(get:{chosen != nil},set:{if !$0 {chosen=nil}}),titleVisibility:.visible){
                if let item=chosen {Button("Last ned og installer"){run(.updates,item)}}
            }message:{Text("Lukk appen først. Homebrew kan også oppdatere avhengigheter.")}
        }
    }
    func run(_ u:Utility,_ item:Catalog.Cask?=nil){
        job=u;report="";casks=[];showing=true
        let location=path
        Task {
            let r=await Task.detached {
                if let item {
                    guard item.valid,let brew=Utility.binary("brew") else{return LocalResult(status:1,output:"Ugyldig valg eller Homebrew mangler.")}
                    return LocalResult.run(brew,["upgrade",item.formula==true ? "--formula":"--cask",item.name])}
                return u.run(location)
            }.value
            let status=r.status==0 ? "Fullført":u == .antivirus && r.status==1 ? "Mulige trusler funnet":"Kunne ikke fullføre"
            if u == .updates,item==nil,r.status==0,let results=Catalog.parse(r.output){
                casks=results;report="\(results.count) tilgjengelige Homebrew-oppdateringer. Kontroller apper og kommandolinjeverktøy før du oppdaterer."
            } else {report=status+"\n\n"+r.output}
            if u == .definitions && r.status==0 &&
                (UserDefaults.standard.bool(forKey:"checkFiles") || UserDefaults.standard.bool(forKey:"watch")) {
                Task.detached(priority:.utility) {
                    if !ResidentAV.refreshAfterUpdate() {
                        await MainActor.run {m.log("ClamAV • kunne ikke klargjøre databasen etter oppdateringen")}
                    }
                }
            }
            if u == .antivirus {m.record(status)}
            m.log(u.rawValue+" • "+(item.map{$0.name+" • "} ?? "")+status);job=nil
            if u == .updates,let item,r.status==0,m.area == .tools {
                showing=false
                m.reset(.apps)
                m.receipt="Homebrew fullførte oppdateringen av "+item.name+"."
            }
        }
    }
}


extension Scanner {
    func requests(_ u:URL,_ b:Bundle?){
        let keys=["NSCameraUsageDescription":"Kamera","NSMicrophoneUsageDescription":"Mikrofon","NSContactsUsageDescription":"Kontakter","NSPhotoLibraryUsageDescription":"Bilder","NSLocationUsageDescription":"Posisjon","NSCalendarsUsageDescription":"Kalender","NSAppleEventsUsageDescription":"Automatisering","NSBluetoothAlwaysUsageDescription":"Bluetooth"]
        let requested=keys.compactMap{key,value in b?.object(forInfoDictionaryKey:key) != nil ? value:nil}.sorted()
        if !requested.isEmpty {rows.append(Entry(u,"Tilgangsforespørsler",0,"Erklært av appen • "+requested.joined(separator:", ")))}
    }
    func leftoverCandidates(){
        for dir in ["Caches","Logs","HTTPStorages","WebKit"] {
        for u in list(home.appendingPathComponent("Library/"+dir)) {
            if Task.isCancelled{return}
            let name=u.lastPathComponent
            guard name.split(separator:".").count>=3,!name.hasPrefix("com.apple."),!name.hasPrefix("group."),NSWorkspace.shared.urlForApplication(withBundleIdentifier:name)==nil else {continue}
            rows.append(Entry(u,"Mulige rester",size(u),"Fant ingen registrert app med denne ID-en. Sjekk før fjerning.",true))
        }
        }
    }
}
extension Entry {
    var evictable:Bool {
        guard cloudPathIsSafe,
            let v=try? URL(fileURLWithPath:url.path).resourceValues(forKeys:[.ubiquitousItemIsUploadedKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey,.isRegularFileKey,.isSymbolicLinkKey]) else{return false}
        return v.isRegularFile==true && v.isSymbolicLink==false && v.ubiquitousItemIsUploaded==true && v.ubiquitousItemHasUnresolvedConflicts==false && v.ubiquitousItemDownloadingStatus == .current
    }
}
struct CompareFiles:View {
    let item:Entry
    @State var show=false
    var source:URL {item.original ?? URL(fileURLWithPath:String(item.detail.dropFirst("Ligner ".count)))}
    var body:some View {
        Button("Sammenlign"){show=true}
        .sheet(isPresented:$show){
            VStack(alignment:.leading,spacing:18){
                HStack {
                    Text(item.original != nil ? "Identiske filer":"Lignende bilder").font(.system(size:24,weight:.medium))
                    Spacer()
                    Button("Lukk"){show=false}.keyboardShortcut(.cancelAction)
                }
                HStack(spacing:14){
                    pane(source,item.original != nil ? "Original":"Referanse",.mint)
                    pane(item.url,item.original != nil ? "Kopi":"Lignende bilde",Color(0xe4abff))
                }
                Text(item.original != nil ? "Klar sammenligner innholdet på nytt før kopien flyttes." : "Bildene kan ha forskjellig kvalitet og innhold. Kontroller begge før du velger.")
                    .font(.callout).foregroundStyle(.white.opacity(0.78))
            }.padding(24).foregroundStyle(.white).background(LinearGradient(colors:[Color(0x431e83),Color(0x110a38)],startPoint:.topLeading,endPoint:.bottomTrailing))
        }
    }
    func pane(_ url:URL,_ title:String,_ tint:Color)->some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Label(title,systemImage:"doc.on.doc.fill").foregroundStyle(tint).fontWeight(.medium)
                Spacer()
                if let values=try? url.resourceValues(forKeys:[.fileSizeKey]),let size=values.fileSize {Text(bytes(Int64(size))).monospacedDigit()}
            }
            Thumb(url:url).clipShape(RoundedRectangle(cornerRadius:10))
            Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle).fontWeight(.semibold)
            Text(url.deletingLastPathComponent().path).lineLimit(2,reservesSpace:true).truncationMode(.middle).opacity(0.74).textSelection(.enabled)
            Button("Vis i Finder"){reveal(url)}
        }.frame(width:290).padding(14).background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:16))
         .overlay(RoundedRectangle(cornerRadius:16).stroke(tint.opacity(0.3)))
    }
}
struct Thumb:View {
    let url:URL
    @State var picture:CGImage?
    var body:some View {
        Group{
            if let picture {Image(decorative:picture,scale:1).resizable().scaledToFit()}
            else {Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:70,height:70)}
        }.frame(width:290,height:235).task{
            let u=url
            picture=await Task.detached{
                guard let source=CGImageSourceCreateWithURL(u as CFURL,nil) else{return nil as CGImage?}
                return CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:600] as CFDictionary)
            }.value
        }
    }
}
extension Model {
    func watchDownloads() async {
        guard let bin=Utility.binary("clamscan") else {message="ClamAV er ikke installert. Overvåking er av.";UserDefaults.standard.set(false,forKey:"watch");return}
        let extra=UserDefaults.standard.stringArray(forKey:"watchFolders") ?? []
        let roots=([home.appendingPathComponent("Downloads")]+extra.map{URL(fileURLWithPath:$0,isDirectory:true)})
        let changes=WatchedChanges()
        var lastError=Date.distantPast
        while !Task.isCancelled {
            let (files,missing,_)=await changes.poll(roots)
            if Task.isCancelled{return}
            var retry=false
            let status=missing>0 ? "Mangler tilgang til "+String(missing)+" mapper":roots.count==1 ? "Overvåker Nedlastinger":"Overvåker "+String(roots.count)+" mapper"
            watchStatus=status
            for start in stride(from:0,to:files.count,by:40){
                if Task.isCancelled{return}
                let batch=Array(files.dropFirst(start).prefix(40))
                watchStatus="Skanner "+String(batch.count)+" nye eller endrede filer …"
                let (result,found)=await Task.detached(priority:.utility){ () -> (LocalResult,Bool) in
                    if let report=ResidentAV.live.scan(batch) {
                        return (report.local,!report.findings.isEmpty)
                    }
                    let fallback=LocalResult.run(bin,["--infected","--follow-file-symlinks=0","--follow-dir-symlinks=0"]+batch.map(\.path))
                    return (fallback,fallback.status==1 || fallback.output.split(separator:"\n").contains{$0.hasSuffix(" FOUND")})
                }.value
                if Task.isCancelled{return}
                if result.status==0 || result.status==1 {await changes.acknowledge(batch)}
                else {retry=true}
                let summary=found ? (result.status==1 ? "Mulig funn":"Mulig funn • ufullstendig kontroll") :
                    (result.status==0 ? "Kontroll fullført":"Skanning mislyktes")
                record(summary)
                watchStatus=status
                if found || (result.status != 0 && Date().timeIntervalSince(lastError)>900) {
                    if !found {lastError=Date()}
                    message=summary+"\n"+String(result.output.prefix(700))
                    log("Mappekontroll • "+summary)
                }
            }
            if retry {watchStatus="Kontroll feilet • prøver igjen om ett minutt"}
            do {try await Task.sleep(for:.seconds(retry ? 60:15))} catch {return}
        }
    }
}
