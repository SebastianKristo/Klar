import SwiftUI

extension Entry {
    var cloudPathIsSafe:Bool {
        let root=home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        return url.standardizedFileURL.path.hasPrefix(root.path+"/") &&
            !ProtectedPaths.covers(url.path,paths:ProtectedPaths.paths) &&
            url.resolvingSymlinksInPath().path==url.path
    }
    var downloadable:Bool {
        guard cloudPathIsSafe,let v=try? url.resourceValues(forKeys:[.isRegularFileKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemIsDownloadingKey]) else{return false}
        return v.isRegularFile==true && v.ubiquitousItemDownloadingStatus == .notDownloaded && v.ubiquitousItemIsDownloading != true
    }
    func releaseCloudCopy()throws {
        let latest=Entry(URL(fileURLWithPath:url.path),group,0)
        guard identity != nil,latest.identity==identity,latest.modified==modified,evictable else{throw CocoaError(.fileWriteNoPermission)}
        try fm.evictUbiquitousItem(at:url)
    }
}

struct CloudAction:View {
    let item:Entry
    @ObservedObject var m:Model
    @State private var confirm=false
    @State private var pending=false
    var body:some View {
        if item.downloadable {
            Button(pending ? "Forespurt":"Last ned"){confirm=true}.disabled(pending)
                .confirmationDialog("Laste ned "+item.name+" fra iCloud?",isPresented:$confirm,titleVisibility:.visible){
                    Button("Last ned "+bytes(item.size)){
                        do {
                            guard item.downloadable else{throw CocoaError(.fileReadNoPermission)}
                            try fm.startDownloadingUbiquitousItem(at:item.url);pending=true
                            m.log("Ba om nedlasting fra iCloud")
                        } catch {m.message=error.localizedDescription}
                    }
                }message:{Text("Nedlastingen bruker nettverk og lokal diskplass. Oppdater listen etterpå.")}
        } else if item.evictable {
            Label("På Macen",systemImage:"icloud.fill").foregroundStyle(.mint).font(.caption)
        }
    }
}

struct CloudReview:View {
    @ObservedObject var m:Model
    @State private var show=false
    @State private var list=[Entry]()
    @State private var progress=0
    @State private var busy=false
    var body:some View {
        Button("Frigjør lokalt"){
            list=m.picked;progress=0;show=true
        }.disabled(m.selected.isEmpty).controlSize(.large).buttonStyle(.borderedProminent)
        .sheet(isPresented:$show){
            VStack(alignment:.leading,spacing:16){
                Text("Behold i iCloud").font(.title.bold())
                Text("Klar ber iCloud fjerne disse lokale kopiene. Du trenger nett for å hente dem igjen. Filer som er endret eller ikke ferdig synkronisert, hoppes over.")
                List(list){item in HStack{Text(item.url.path).lineLimit(2).truncationMode(.middle);Spacer();Text(bytes(item.size))}}
                if busy {ProgressView(value:Double(progress),total:Double(max(1,list.count)))}
                HStack{
                    Button("Avbryt"){show=false}.keyboardShortcut(.cancelAction)
                    Spacer()
                    Button("Frigjør "+String(list.count)+" lokale kopier"){run()}.buttonStyle(.borderedProminent)
                }
            }.disabled(busy).interactiveDismissDisabled(busy).padding(24).frame(width:610,height:425)
        }
    }
    private func run(){
        busy=true
        Task {
            var accepted=0
            for item in list {
                let ok=await Task.detached{(try? item.releaseCloudCopy()) != nil}.value
                if ok {accepted+=1}
                progress+=1
            }
            busy=false;show=false
            let info="iCloud godtok "+String(accepted)+" av "+String(list.count)+" forespørsler om å fjerne lokale kopier."
            m.log(info);m.message=info;m.scan()
        }
    }
}
