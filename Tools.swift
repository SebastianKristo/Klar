import SwiftUI
struct Toolbox:View {
    @ObservedObject var m:Model
    let scans:[(Area,String)]=[(.clean,"Verktøybuffer"),(.speed,"Kontroller oppstart"),(.apps,"Mulige rester"),(.guarding,"Tilgangsforespørsler"),(.clean,"Utviklerbuffer"),(.files,"Lokale KI-modeller"),(.clean,"Nettleserbuffer"),(.clean,"Hurtigbuffer"),(.clean,"Logger"),(.clean,"E-postvedlegg"),(.clean,"Papirkurv"),(.clean,"iOS-kopier"),(.files,"Duplikater"),(.files,"Lignende bilder"),(.files,"Store filer"),(.files,"Gamle filer"),(.apps,"Installerte apper"),(.apps,"Tilknyttede filer"),(.apps,"Installasjonsfiler"),(.guarding,"Må undersøkes"),(.speed,"Prosesser"),(.speed,"Brukeragenter"),(.speed,"Bakgrunnstjenester")]
    let links=[
        ("Påloggingsobjekter","x-apple.systempreferences:com.apple.LoginItems-Settings.extension"),
        ("Personvern og sikkerhet","x-apple.systempreferences:com.apple.preference.security"),
        ("Programvareoppdatering","x-apple.systempreferences:com.apple.Software-Update-Settings.extension"),
        ("App Store","macappstore://showUpdatesPage"),
        ("Diskverktøy","file:///System/Applications/Utilities/Disk%20Utility.app"),
        ("Time Machine","x-apple.systempreferences:com.apple.Time-Machine-Settings.extension"),
        ("Aktivitetsmonitor","file:///System/Applications/Utilities/Activity%20Monitor.app"),
        ("Lagring","x-apple.systempreferences:com.apple.settings.Storage")]
    var body:some View {
        ScrollView{
            VStack(alignment:.leading,spacing:16){
                Text("Vedlikehold og sikkerhet").font(.title.bold())
                Maintenance(m:m)
                ExtraTools(m:m)
                HStack{MailReview();BrowserReview(m:m);Button("Lokale e-postvedlegg"){m.reset(.clean);m.scan("E-postvedlegg")}}.controlSize(.large)
                ProjectPicker(m:m)
                Text("Velg en skanning").font(.title.bold())
                Text("Filsøk i "+m.folder.path).font(.caption).opacity(0.7)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:195))]){
                    ForEach(scans.indices,id:\.self){i in
                        let (a,name)=scans[i]
                        Button{m.reset(a);m.scan(name)}label:{
                            HStack{Medal(a:a);Text(name);Spacer()}.padding(12).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
                        }.buttonStyle(.plain)
                    }
                }
                Text("Åpne i macOS").font(.title2.bold())
                LazyVGrid(columns:[GridItem(.adaptive(minimum:195))]){
                    ForEach(links.indices,id:\.self){i in
                        Button{openLink(links[i].1)}label:{Label(links[i].0,systemImage:"arrow.up.right.square").frame(maxWidth:.infinity,alignment:.leading)}.controlSize(.large)
                    }
                }
                Button("Skjermvask • svart skjerm til du trykker Esc"){Curtain.shared.show()}
                Button("Vis lokale Time Machine-øyeblikksbilder"){
                    let result=command("/usr/bin/tmutil",["listlocalsnapshots","/"])
                    m.message=result.isEmpty ? "Kunne ikke hente oversikten.":result
                }
            }.padding(26)
        }
    }
}

@MainActor final class Curtain {
    static let shared=Curtain()
    var windows=[NSWindow]()
    var monitor:Any?
    func show(){
        guard windows.isEmpty else{return}
        for screen in NSScreen.screens {
            let w=NSWindow(contentRect:screen.frame,styleMask:.borderless,backing:.buffered,defer:false)
            w.isReleasedWhenClosed=false;w.level = .screenSaver;w.backgroundColor = .black
            w.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];w.orderFrontRegardless()
            windows.append(w)
        }
        monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown]){[weak self] e in
            if e.keyCodeIfKeyboard==53 || e.clickCountIfMouse>=2 {self?.hide()}
            return nil
        }
    }
    func hide(){
        if let monitor {NSEvent.removeMonitor(monitor)}
        monitor=nil
        windows.forEach{$0.close()};windows=[]
    }
}
extension NSEvent {
    var keyCodeIfKeyboard:UInt16 {type == .keyDown ? keyCode:0}
    var clickCountIfMouse:Int {type == .leftMouseDown ? clickCount:0}
}
