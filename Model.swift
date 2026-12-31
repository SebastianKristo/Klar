import SwiftUI
@MainActor final class Model:ObservableObject {
    @Published var availableVersion:String?
    let memoryCare=MemoryCare()
    @Published var modules:Set<Area> = {
        let saved=UserDefaults.standard.array(forKey:"smartModules") as? [Int] ?? []
        let valid=Set(parts.filter{saved.contains($0.id)})
        return valid.isEmpty ? Set(parts):valid
    }()
    @Published var area=Area.smart
    @Published var stage:Area?
    @Published var done=false
    @Published var projectScan=false
    @Published var inspected=0
    @Published var current=""
    @Published var detail:Area?
    @Published var receipt:String?
    @Published var rows=[Entry]()
    @Published var selected=Set<URL>()
    @Published var filter=""
    @Published var query=""
    @Published var skipped=0
    @Published var denied=[String]()
    var retryTarget=""
    @Published var moved=0
    @Published var more=[URL]()
    @Published var folder=home.appendingPathComponent("Downloads")
    @Published var lens=home
    @Published var cloudSelection:URL?
    var past=[URL](), future=[URL]()
    func navigate(_ url:URL){
        guard url.path != lens.path else{return}
        past.append(lens);future=[];lens=url;scan()
    }
    func step(_ forward:Bool){
        if forward,let url=future.popLast(){past.append(lens);lens=url}
        else if !forward,let url=past.popLast(){future.append(lens);lens=url}
        else {return}
        scan()
    }
    @Published var history=UserDefaults.standard.stringArray(forKey:"history") ?? []
    @Published var message=""
    @Published var reviewing=false
    @Published var moving=false
    @Published var stopAfterItem=false
    var moveQueue=[Entry]()
    @Published var watchStatus="Nedlastingskontroll av"
    @Published var lastCheck=UserDefaults.standard.string(forKey:"lastCheck") ?? "Ingen kontroll registrert"
    @Published var antivirus=""
    var monitor:Task<Void,Never>?
    func record(_ status:String){
        lastCheck=Date().formatted(date:.omitted,time:.shortened)+" · "+status
        UserDefaults.standard.set(lastCheck,forKey:"lastCheck")
    }
    @Published var background=[Area:ScanSession]()
    var job:Task<Void,Never>?
    var token=UUID()
    var scoped:[Entry]{guard let detail,detail != .smart,detail != area else{return rows};return rows.filter{detail.categories.contains($0.group)}}
    var groups:[String]{Set(scoped.map(\.group)).sorted()}
    var visible:[Entry]{scoped.filter{(filter.isEmpty || $0.group==filter) && (query.isEmpty || $0.url.path.localizedCaseInsensitiveContains(query) || $0.detail.localizedCaseInsensitiveContains(query))}}
    var selectedOriginals:Set<URL> {
        Set(rows.compactMap(\.original)).intersection(selected)
    }
    var picked:[Entry]{
        var seen=Set<URL>()
        return rows.filter{selected.contains($0.url) && seen.insert($0.url).inserted}
    }
    func log(_ s:String){
        history=Array((([Date().formatted(date:.abbreviated,time:.shortened)+"    "+s])+history).prefix(100))
        UserDefaults.standard.set(history,forKey:"history")
    }
    func reset(_ a:Area){
        if a != area {switchArea(a);return}
        clearView(a)
    }
    func clearView(_ a:Area){
        retryTarget="";
        denied=[];inspected=0;cloudStack=[];token=UUID();job?.cancel();job=nil;projectScan=false;current="";antivirus="";detail=nil;receipt=nil;skipped=0;stage=nil;done=false;rows=[];selected=[];filter="";query="";area=a
    }
    func choose(){
        let p=NSOpenPanel();p.canChooseFiles=false;p.allowsMultipleSelection=area == .files;p.canChooseDirectories=true
        if p.runModal() == .OK,let u=p.url {
            if area == .lens {past=[];future=[];lens=u} else {
                let roots=uniqueRoots(p.urls)
                guard let first=roots.first else{return}
                folder=first;more=Array(roots.dropFirst())
            }
            scan()
        }
    }
    @Published var cloudStack=[URL]()
    func openCloud(_ url:URL){
        guard let v=try? url.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]),v.isDirectory==true,v.isSymbolicLink==false else{message="Kan ikke åpne skymappen.";return}
        cloudStack.append(url);scan()
    }
    func backCloud(){if !cloudStack.isEmpty {cloudStack.removeLast()};scan()}
    func scan(_ target:String=""){
        guard stage==nil, !moving else{return}
        let previousPath=cloudStack
        reset(area)
        if area == .cloud {cloudStack=previousPath}
        let folderInCloud=cloudStack.last
        let a=area,root=a == .lens ? lens : a == .files ? folder:home.appendingPathComponent("Downloads")
        let id=token
        let extras=more
        let plan=modules
        let check=UserDefaults.standard.bool(forKey:"checkFiles")
        retryTarget=target
        projectScan=target=="Prosjektfiler"
        stage=a
        let limit=Int64(Int(UserDefaults.standard.string(forKey:"limit") ?? "") ?? 100)*1000000
        let days=Int(UserDefaults.standard.string(forKey:"days") ?? "") ?? 180
        let started=ProcessInfo.processInfo.systemUptime
        job=Task.detached(priority:.userInitiated){[weak self] in
            let engine=Scanner();engine.check=check;engine.plan=plan;engine.additionalRoots=extras
            let report:@Sendable (Area,[Entry])->Void = { [weak self] part,previous in
                Task { @MainActor in self?.receive(id,stage:part,rows:previous) }
            }
            engine.update={ [weak self, weak engine] name in
                let inspected=engine?.inspected ?? 0
                Task { @MainActor in self?.receive(id,inspected:inspected,current:name) }
            }
            if target=="Nettleserbuffer" {
                engine.profileCaches()
            } else if target=="E-postvedlegg" {
                for path in ["Library/Containers/com.apple.mail/Data/Library/Mail Downloads","Library/Mail Downloads"] {
                    engine.add(home.appendingPathComponent(path),target,true)
                }
                engine.rows.sort{$0.size>$1.size}
            } else if a == .cloud,let cloud=folderInCloud {engine.add(cloud,cloud.lastPathComponent);engine.rows.sort{$0.size>$1.size}} else if target=="Prosjektfiler" {engine.projects(root)} else {engine.run(a,root,limit,days,report)}
            if Task.isCancelled{return}
            await self?.finish(engine,id,target,ProcessInfo.processInfo.systemUptime-started)
        }
    }
    func finish(_ engine:Scanner,_ id:UUID,_ target:String,_ elapsed:Double){
        if token != id {
            guard let key=background.first(where:{$0.value.id==id && $0.value.stage != nil})?.key,
                  var result=background[key] else{return}
            result.task=nil;result.stage=nil;result.rows=engine.rows
            result.antivirus=engine.antivirus;result.skipped=engine.skipped
            result.denied=engine.denied.sorted();result.target=target;result.current=""
            background[key]=result
            if !result.antivirus.isEmpty {record(result.antivirus);log(result.antivirus)}
            log(key.title+" • \(result.rows.count) oppføringer • \(result.skipped) hoppet over • "+String(format:"%.2f s",elapsed))
            return
        }
        job=nil;token=UUID();rows=engine.rows;antivirus=engine.antivirus;if !antivirus.isEmpty {record(antivirus);log(antivirus)};denied=engine.denied.sorted();retryTarget=target;skipped=engine.skipped;stage=nil;done=true;filter=target
        log(area.title+" • \(rows.count) oppføringer • \(skipped) hoppet over • "+String(format:"%.2f s",elapsed))
    }
    var cleanupPlan:[Entry] {
        // One URL may also appear under a size or date category.
        var copies=[URL:Entry]()
        for e in rows where e.original != nil {copies[e.url]=e}
        return picked.map{copies[$0.url] ?? $0}
    }
    func trash(){
        guard selectedOriginals.isEmpty else{return}
        let items=cleanupPlan
        guard !moving,!items.isEmpty else{return}
        moveQueue=items
        moving=true;moved=0;stopAfterItem=false
        Task {
            let before=freeDisk()
            var failed=[String]()
            for item in items {
                if stopAfterItem {break}
                let success=await Task.detached{(try? item.move()) != nil}.value
                if !success {failed.append(item.name)}
                else {
                    let prefs=UserDefaults.standard
                    prefs.set(prefs.double(forKey:"movedTotal")+Double(item.size),forKey:"movedTotal")
                    if item.group=="Installerte apper" {prefs.set(prefs.integer(forKey:"removedApps")+1,forKey:"removedApps")}
                }
                moved+=1
            }
            let delta=freeDisk()-before
            moving=false;reviewing=false;moveQueue=[]
            let result=(moved<items.count ? "Stoppet. \(items.count-moved) ble ikke behandlet. ":"")+"Flyttet \(moved-failed.count) av \(items.count) til papirkurven. Endring i ledig plass på hjemmedisken "+(delta>0 ? "+":"")+bytes(delta)+"."
            log(result);reset(area)
            receipt=result+(failed.isEmpty ? " Du kan legge filene tilbake fra Finder.":" Kunne ikke flytte "+failed.prefix(3).joined(separator:", ")+". Kontroller tilgang, åpne apper og endrede filer.")
        }
    }
}
func openLink(_ s:String){if let u=URL(string:s){NSWorkspace.shared.open(u)}}
func reveal(_ u:URL){NSWorkspace.shared.activateFileViewerSelecting([u])}
struct Storage:View {
    @State var used:Double={
        guard let a=try? fm.attributesOfFileSystem(forPath:home.path),let f=a[.systemFreeSize] as? NSNumber,let t=a[.systemSize] as? NSNumber else {return 0}
        return 1-f.doubleValue/t.doubleValue
    }()
    @State var free="–"
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            Label((try? home.resourceValues(forKeys:[.volumeNameKey]))?.volumeName ?? "Lagring",systemImage:"internaldrive").fontWeight(.medium)
            GeometryReader { geo in
                Capsule().fill(.white.opacity(0.16)).overlay(alignment:.leading){
                    Capsule().fill(used>0.9 ? Color.orange:Color.mint).frame(width:geo.size.width*used)
                }
            }.frame(height:5)
            Text(free+" ledig").font(.caption).opacity(0.65)
        }.task {
            repeat {
                if let info=try? fm.attributesOfFileSystem(forPath:home.path),let f=info[.systemFreeSize] as? NSNumber,let total=info[.systemSize] as? NSNumber {
                    used=1-f.doubleValue/total.doubleValue;free=bytes(f.int64Value)
                }
                try? await Task.sleep(for:.seconds(5))
            } while !Task.isCancelled
        }
    }
}
