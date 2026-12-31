import SwiftUI
import ServiceManagement
struct DailyOption:View {
    static var agent:SMAppService { .agent(plistName:"no.local.klar.daily.plist") }
    @State var status=Self.agent.status
    @State var error=""
    var body:some View {
        VStack(alignment:.leading){
            Toggle("Daglig kontroll kl. 12",isOn:Binding(get:{status == .enabled || status == .requiresApproval},set:{on in
                do {if on {try Self.agent.register()} else {try Self.agent.unregister()};error=""}
                catch let e {error=e.localizedDescription}
                status=Self.agent.status
            }))
            Text("Egen bakgrunnsjobb henter virusdefinisjoner og skanner Nedlastinger med ClamAV, også når Klar er avsluttet. Ingen filer flyttes.").font(.caption)
            if status == .requiresApproval {Button("Godkjenn i Påloggingsobjekter"){SMAppService.openSystemSettingsLoginItems()}}
            if !error.isEmpty {Text(error).foregroundStyle(.orange)}
            if let report=DailyReport.latest {Text(report).font(.caption.bold())}
        }
    }
}
struct Vault {
    let base:URL
    init(_ directory:URL=home.appendingPathComponent("Downloads")){base=directory}
    var folder:URL {base.appendingPathComponent(".Klar-Karantene",isDirectory:true)}
    struct Record:Codable,Identifiable {let id:UUID;let name:String;let reason:String;let date:Date}
    func data(_ id:UUID)->URL {folder.appendingPathComponent(id.uuidString+".isolert")}
    func meta(_ id:UUID)->URL {folder.appendingPathComponent(id.uuidString+".json")}
    func check() throws {
        let attrs=try fm.attributesOfItem(atPath:folder.path)
        guard folder.resolvingSymlinksInPath().path==folder.path,attrs[.type] as? FileAttributeType == .typeDirectory,
              attrs[.ownerAccountID] as? Int == Int(getuid()),attrs[.posixPermissions] as? Int == 0o700 else {throw CocoaError(.fileWriteNoPermission)}
    }
    func records()->[Record] {
        guard (try? check()) != nil else{return []}
        return ((try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []).compactMap {u in
            guard u.pathExtension=="json",(try? fm.attributesOfItem(atPath:u.path))?[.type] as? FileAttributeType == .typeRegular,
                  let r=try? JSONDecoder().decode(Record.self,from:Data(contentsOf:u)),u.lastPathComponent==meta(r.id).lastPathComponent,fm.fileExists(atPath:data(r.id).path) else{return nil}
            return r
        }
    }
    func contains(_ url:URL)->Bool {
        let path=url.standardizedFileURL.path
        return path.hasPrefix(base.standardizedFileURL.path+"/") && !path.hasPrefix(folder.path+"/") && path != folder.path
    }
    func isolate(_ e:Entry)throws {
        guard e.group=="ClamAV-funn",contains(e.url),
              (try fm.attributesOfItem(atPath:e.url.path))[.type] as? FileAttributeType == .typeRegular else{throw CocoaError(.fileWriteNoPermission)}
        try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try check()
        try e.validate(isolating:true)
        let relative=String(e.url.standardizedFileURL.path.dropFirst(base.standardizedFileURL.path.count+1))
        let r=Record(id:UUID(),name:relative,reason:e.detail,date:Date())
        try JSONEncoder().encode(r).write(to:meta(r.id),options:.withoutOverwriting)
        guard renamex_np(e.url.path,data(r.id).path,UInt32(RENAME_EXCL))==0 else{
            let err=POSIXErrorCode(rawValue:errno) ?? .EACCES
            try? fm.removeItem(at:meta(r.id))
            throw POSIXError(err)
        }
    }
    func restore(_ r:Record)throws {
        try check()
        let dest=base.appendingPathComponent(r.name)
        let parent=dest.deletingLastPathComponent()
        guard r.name.components(separatedBy:"/").allSatisfy({!["",".",".."].contains($0)}),
              !r.name.utf8.contains(0),contains(dest),parent.resolvingSymlinksInPath().path==parent.path,
              (try fm.attributesOfItem(atPath:parent.path))[.type] as? FileAttributeType == .typeDirectory,
              !ProtectedPaths.covers(dest.path,paths:ProtectedPaths.paths),
              (try fm.attributesOfItem(atPath:data(r.id).path))[.type] as? FileAttributeType == .typeRegular else{throw CocoaError(.fileWriteNoPermission)}
        guard renamex_np(data(r.id).path,dest.path,UInt32(RENAME_EXCL))==0 else{throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EACCES)}
        try? fm.removeItem(at:meta(r.id))
    }
}
struct VaultView:View {
    @Environment(\.dismiss) var dismiss
    @State var items=Vault().records()
    @State var chosen:Vault.Record?
    @State var error=""
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Label("Karantene",systemImage:"lock.shield.fill").font(.title.bold())
            Text("Filer er flyttet til en skjult mappe i Nedlastinger. Dette er lokal oppbevaring og hindrer ikke at andre programmer åpner filene.")
            List(items){r in HStack{VStack(alignment:.leading){Text(r.name);Text(r.reason+" • "+r.date.formatted()).font(.caption)};Spacer();Button("Gjenopprett"){chosen=r}}}
                .overlay{if items.isEmpty {Text("Ingen isolerte filer")}}
            Text(error).foregroundStyle(.orange)
            Button("Ferdig"){dismiss()}.keyboardShortcut(.defaultAction)
        }.padding(24).frame(width:580,height:400)
        .confirmationDialog("Legge en mulig skadelig fil tilbake i Nedlastinger?",isPresented:Binding(get:{chosen != nil},set:{if !$0 {chosen=nil}}),titleVisibility:.visible){
            if let r=chosen {Button("Gjenopprett "+r.name){do {try Vault().restore(r);items=Vault().records();error=""} catch let e {error=e.localizedDescription}}}
        }
    }
}
struct VaultButton:View {
    @State var show=false
    var body:some View {Button("Åpne karantene"){show=true}.sheet(isPresented:$show){VaultView()}}
}
struct Isolate:View {
    @ObservedObject var m:Model
    let item:Entry
    @State var ask=false
    var body:some View {
        Button("Isoler"){ask=true}.confirmationDialog("Flytte "+item.name+" til lokal karantene?",isPresented:$ask,titleVisibility:.visible){
            Button("Flytt til karantene"){
                do {try Vault().isolate(item);m.rows.removeAll{$0.url==item.url};m.selected.remove(item.url);m.log("Flyttet én fil til karantene")}
                catch {m.message=error.localizedDescription}
            }
        }
    }
}

enum DailyReport {
    static var latest:String? {
        let path=home.appendingPathComponent("Library/Application Support/Klar/schedule.txt")
        guard let date=(try? path.resourceValues(forKeys:[.contentModificationDateKey]))?.contentModificationDate,
              let text=try? String(contentsOf:path,encoding:.utf8) else{return nil}
        return date.formatted()+" • "+text
    }
}
