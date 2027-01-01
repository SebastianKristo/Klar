import SwiftUI
import QuickLook

@main struct Klar:App {
    @NSApplicationDelegateAdaptor(StatusIcon.self) var status
    @StateObject var m=StatusIcon.model
    var body:some Scene {
        Window("Klar",id:"main"){
            MainView(m:m).background(WindowSetup()).frame(minWidth:962,minHeight:675).preferredColorScheme(.dark)
        }.windowStyle(.hiddenTitleBar).defaultSize(width:1100,height:690)
        .commands {
            CommandGroup(after:.appSettings){
                UpdateButton()
                Button("Vis Klar-ikonet på nytt"){
                    UserDefaults.standard.set(true,forKey:"showMenu")
                    status.apply(recreate:true)
                }
            }
        }
        Window("Oppdater Klar",id:"updates"){ KlarUpdateView(m:m) }.windowResizability(.contentSize)
        Settings { Preferences(m:m) }
    }
}
struct Preferences:View {
    @ObservedObject var m:Model
    @AppStorage("checkFiles") var check=false
    @AppStorage("statusCPU") var statusCPU=false
    @AppStorage("showMenu") var showMenu=true
    @AppStorage("effects") var effects=true
    @AppStorage("volume") var volume=0.27
    @AppStorage("limit") var limit="100"
    @AppStorage("watch") var watch=false
    @AppStorage("days") var days="180"
    var body:some View {
        Form {
            UpdateButton()
            StartupOption()
            DailyOption()
            ExclusionList()
            Toggle("Vis Klar i menylinjen",isOn:$showMenu).onChange(of:showMenu){StatusIcon.current?.apply()}
            if showMenu {
                Toggle("Vis CPU-bruk ved ikonet",isOn:$statusCPU).onChange(of:statusCPU){StatusIcon.current?.apply()}
                Button("Vis ikonet på nytt"){StatusIcon.current?.apply(recreate:true)}
                Text("Hvis macOS skjuler ikonet, kan du også åpne menyen fra skjermsymbolet i Klar.").font(.caption)
            }
            Toggle("Lydeffekter",isOn:$effects)
            Slider(value:$volume,in:0...1,onEditingChanged:{active in if !active {FX.play("finish")}}){Text("Volum")}.disabled(!effects)
            Divider()
            Picker("Store filer fra",selection:$limit){ForEach(["10","50","100","500","1000"],id:\.self){Text($0+" MB")}}
            Picker("Sist endret for mer enn",selection:$days){ForEach(["30","90","180","365"],id:\.self){Text($0+" dager siden")}}
            Text("Gjelder neste skanning i Mine filer.").foregroundStyle(.secondary)
            Divider()
            Toggle("Virussøk i Nedlastinger ved Smart pleie og Beskyttelse",isOn:$check).disabled(!Shield.available)
            Toggle("Skann nye filer med ClamAV",isOn:$watch).onChange(of:watch){m.configureWatch(watch)}.disabled(Utility.binary("clamscan")==nil)
            WatchFolders(m:m)
            Text(Utility.binary("clamscan")==nil ? "ClamAV mangler.":"Gjelder nye og endrede filer mens Klar kjører. Krever oppdatert database.").font(.caption)
        }.formStyle(.grouped).frame(width:560,height:610)
    }
}
struct MainView:View {
    @ObservedObject var m:Model
    @AppStorage("watch") var watch=false
    @Environment(\.accessibilityReduceMotion) var reduce
    @AppStorage("checkFiles") var checkFiles=false
    @AppStorage("accessGuide32") var seen=false
    @State private var hoveredModule:Area?
    @Namespace var sidebar
    @State var guide=false
    @State var live=false
    @State var menuVisible=false
    @Environment(\.openWindow) var showWindow
    @Environment(\.openSettings) var showSettings
    var compact:Bool {m.done || m.stage != nil || m.receipt != nil}
    var landing:Bool {!compact && m.area.id<8}
    var dashboard:Bool {m.area == .smart && compact && m.detail==nil && m.receipt==nil}
    var body:some View {
        ZStack(alignment:.bottom){
            HStack(spacing:0){
                VStack(spacing:9){
                    ForEach(Area.allCases){a in
                        if a == .tools {Spacer(minLength:8)}
                        Button{m.switchArea(a)}label:{
                            HStack(spacing:14){
                                Medal(a:a).saturation(m.area==a ? 1:0.13)
                                if !compact {Text(a.title).font(.system(size:13,weight:.medium)).lineLimit(1);Spacer()}
                            }.padding(.horizontal,compact ? 10:16).frame(height:45)
                            .contentShape(Rectangle())
                            .background{
                                if m.area==a {
                                    RoundedRectangle(cornerRadius:15).fill(.linearGradient(colors:[a.tint.opacity(0.25),.white.opacity(0.09)],startPoint:.topLeading,endPoint:.bottomTrailing))
                                        .matchedGeometryEffect(id:"selection",in:sidebar)
                                }
                            }
                            .overlay(RoundedRectangle(cornerRadius:15).stroke(.white.opacity(m.area==a ? 0.15:0),lineWidth:0.8))
                        .overlay(alignment:.topTrailing){
                                if let saved=m.background[a] {Circle().fill(saved.stage==nil ? Color.mint:Color.cyan).frame(width:9,height:9).shadow(color:a.tint,radius:4).padding(4)}
                                else if m.done && m.area==a {Circle().fill(.white).frame(width:10,height:10).shadow(color:a.tint,radius:4).padding(4).background(.white.opacity(0.26),in:Circle()).offset(x:4,y:-5)}
                            }
                        }.buttonStyle(.plain).accessibilityLabel(a.title)
                        .onHover { inside in
                            if inside {hoveredModule=a}
                            else if hoveredModule==a {hoveredModule=nil}
                        }
                        .overlay(alignment:.leading){
                            if compact && hoveredModule==a {
                                ModuleHint(area:a,running:m.area==a ? m.stage != nil : m.background[a]?.stage != nil,
                                           finished:m.area==a ? m.done : m.background[a] != nil && m.background[a]?.stage == nil)
                                    .offset(x:60)
                                    .transition(.opacity)
                            }
                        }
                        .zIndex(hoveredModule==a ? 1:0)
                        .animation(reduce ? nil:.easeOut(duration:0.10),value:hoveredModule==a)
                    }
                }.padding(.horizontal,14).padding(.top,60).padding(.bottom,21).frame(width:compact ? 76:222).zIndex(10)
                Rectangle().fill(LinearGradient(colors:[.clear,.white.opacity(0.1),.clear],startPoint:.top,endPoint:.bottom)).frame(width:1)
                VStack(spacing:0){
                    ZStack {
                        if !landing && m.background.isEmpty {Text(m.detail?.title ?? m.area.title).opacity(0.8)}
                        HStack{
                            if compact {
                                Button{if m.detail != nil {m.detail=nil;m.filter="";m.query=""} else {m.reset(m.area)}}label:{Label(m.detail != nil ? "Oversikt":"Start på nytt",systemImage:"chevron.left")}
                            }
                            Spacer()
                            BackgroundScanLink(m:m)
                            if m.background.isEmpty,let availableVersion=m.availableVersion {
                                Button("Oppdater til \(availableVersion)") { showWindow(id:"updates") }
                                    .foregroundStyle(.white).padding(.horizontal,10).padding(.vertical,5)
                                    .background(.blue.opacity(0.75),in:Capsule())
                            }
                            Button{live=true}label:{Image(systemName:"waveform.path.ecg")}.help("Systemoversikt").accessibilityLabel("Systemoversikt")
                            Button{menuVisible.toggle()}label:{Image(systemName:"menubar.rectangle")}.help("Åpne Klar-menyen").accessibilityLabel("Åpne Klar-menyen")
                                .popover(isPresented:$menuVisible,arrowEdge:.bottom){MenuContent(m:m,narrow:true).fixedSize()}
                            Button{guide=true}label:{Image(systemName:"questionmark.circle")}.help("Kom i gang")
                            SettingsLink{Image(systemName:"gearshape")}.help("Innstillinger")
                        }.buttonStyle(.plain).opacity(0.75)
                    }.padding(.horizontal,24).frame(height:51)
                    Group {
                        if let receipt=m.receipt {
                            CompletionCard(m:m,receipt:receipt)
                        } else if m.area == .tools {Toolbox(m:m)}
                        else if m.area == .history {activity}
                        else if dashboard {Overview(m:m)}
                        else if m.done && m.area == .lens {LensExplorer(m:m)}
                        else if m.done && m.detail == nil && m.filter.isEmpty && !m.projectScan && [.files,.speed,.clean,.guarding].contains(m.area) {Highlights(m:m)}
                        else if m.done {Results(m:m)}
                        else if let a=m.stage {
                            VStack(spacing:20){Hero(a:a).overlay{ScanSweep()};Text("Skanner …").font(.largeTitle);Text(m.current).lineLimit(1).truncationMode(.middle)}
                                .frame(maxWidth:.infinity,maxHeight:.infinity).padding(.bottom,60)
                        } else {Landing(m:m)}
                    }.id("\(m.area.id)-\(compact)-\(m.done)-\(m.detail?.id ?? 0)")
                    .transition(reduce ? .opacity:.asymmetric(insertion:.modifier(active:ModuleMotion(hidden:true),identity:ModuleMotion(hidden:false)),removal:.opacity.combined(with:.scale(scale:0.97))))
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            if landing || dashboard || m.stage != nil {
                Orb(label:m.stage != nil ? "Stopp":m.done ? (m.selected.isEmpty ? "Vis alle":"Sjekk"):"Skann",a:m.area,busy:m.stage != nil){
                    if m.stage != nil {m.reset(m.area)}
                    else if !m.done && m.area == .cloud,let url=m.cloudSelection {m.openCloud(url)}
                    else if !m.done {m.scan()}
                    else if m.selected.isEmpty {m.detail = .smart}
                    else {m.reviewing=true}
                }.overlay{if dashboard && m.done {SparkBurst()}}.padding(.leading,compact ? 76:222).padding(.bottom,18)
            }
        }.background{
            Sky(area:m.area)
            if dashboard && !m.done {
                LinearGradient(colors:[Color(0x622385),Color(0x351665),Color(0x100941)],startPoint:.topLeading,endPoint:.bottomTrailing)
             } else if (m.done && [.lens,.clean,.speed,.files,.guarding,.apps].contains(m.area)) || m.area == .cloud || (m.area == .apps && m.receipt != nil) {
                ModuleSky(area:m.area)
            } else if m.receipt != nil {
                LinearGradient(colors:[Color(0x715fab),Color(0x25234d)],startPoint:.leading,endPoint:.trailing)
            }
            if let stage=m.stage {
                RadialGradient(colors:[stage.tint.opacity(0.25),.clear],center:UnitPoint(x:0.2+Double(stage.id)*0.118,y:0.53),startRadius:0,endRadius:480)
                    .animation(reduce ? nil:.easeInOut(duration:0.7),value:stage)
            }
        }.clipped().ignoresSafeArea().foregroundStyle(.white)
        .animation(reduce ? nil:.spring(duration:0.44,bounce:0.08),value:compact)
        .animation(reduce ? nil:.spring(duration:0.42,bounce:0.09),value:m.area)
        .animation(reduce ? nil:.easeInOut(duration:0.26),value:m.detail)
        .animation(reduce ? nil:.easeInOut(duration:0.32),value:m.done)
        .onChange(of:checkFiles,initial:true){ _,enabled in
            if enabled {Task.detached(priority:.utility){ResidentAV.shared.prepare()}}
        }
        .onChange(of:m.area){ _, next in
            FX.play("select")
            if next == .guarding && !m.done {
                Task.detached(priority:.utility){ResidentAV.shared.prepare()}
            }
        }
        .onChange(of:m.stage){old,new in if !m.background.isEmpty {return} else if old==nil && new != nil {FX.play("start")} else if new==nil && !m.done {FX.play("stop")} else if new != nil {FX.play("tap")}}
        .onChange(of:m.done){if m.done {FX.play("finish")}}
        .onChange(of:m.selected){FX.play("tap")}
        .onChange(of:m.detail){FX.play("tap")}
        .onChange(of:m.reviewing){if m.reviewing {FX.play("select")}}
        .onChange(of:m.receipt){if m.receipt != nil {FX.play("finish")}}
        .sheet(isPresented:$live){LiveSheet(care:m.memoryCare)}
        .sheet(isPresented:$guide,onDismiss:{seen=true}){Guide()}
        .onAppear{
            let main=showWindow,settings=showSettings
            StatusIcon.showMain={StatusIcon.current?.foreground();main(id:"main");NSApp.activate(ignoringOtherApps:true)}
            StatusIcon.updates={main(id:"updates")}
            StatusIcon.settings={settings()}
            if !seen {guide=true};if watch && m.monitor==nil {m.configureWatch(true)}}
        .sheet(isPresented:$m.reviewing){Review(m:m)}
        .alert("Klar",isPresented:Binding(get:{!m.message.isEmpty},set:{_ in m.message=""})){Button("OK"){m.message=""}}message:{Text(m.message)}
    }
    var activity:some View {
        VStack {
            Text("Aktivitetslogg").font(.largeTitle.bold())
            Storage().frame(width:300).padding();if m.history.isEmpty {ContentUnavailableView("Ingen aktivitet ennå",systemImage:"clock")}
            else {
                ScrollView {ForEach(m.history.indices,id:\.self){i in
                    Text(m.history[i]).frame(maxWidth:.infinity,alignment:.leading).padding();Divider()
                }}
                Button("Tøm loggen"){m.history=[];UserDefaults.standard.removeObject(forKey:"history")}
            }
        }.padding(30).frame(maxHeight:.infinity)
    }
}
struct Results:View {
    @State var preview:URL?
    @ObservedObject var m:Model
    var body:some View {
        let items=m.visible
        VStack(spacing:14){
            if !m.antivirus.isEmpty && (m.area == .guarding || m.detail == .guarding || m.detail == .smart) {
                Button(m.antivirus){if m.groups.contains("ClamAV-funn"){m.filter="ClamAV-funn";m.query=""}}
            }
            if m.area == .cloud,let folder=m.cloudStack.last {
                HStack {Button("Tilbake"){m.backCloud()};Text(folder.path).lineLimit(1).truncationMode(.middle);Spacer()}
            } else {
                Text(m.projectScan ? "Sjekk innholdet. Prosjektene kan kreve ny bygging eller installasjon av avhengigheter etter opprydding.":(m.detail ?? m.area).intro).multilineTextAlignment(.center).opacity(0.8)
            }
            HStack {
                Picker("",selection:$m.filter){
                    Text("Alle kategorier").tag("")
                    ForEach(Set(m.groups+[m.filter]).sorted().filter{!$0.isEmpty},id:\.self){g in Text(g).tag(g)}
                }.labelsHidden().frame(width:195)
                Text("\(items.count) treff").monospacedDigit().contentTransition(.numericText()).foregroundStyle(.secondary)
                Spacer()
                TextField("Søk etter navn eller sti",text:$m.query).frame(maxWidth:220)
                Button{m.scan(m.projectScan ? "Prosjektfiler":(["Nettleserbuffer","E-postvedlegg"].contains(m.filter) && m.area == .clean ? m.filter:""))}label:{Image(systemName:"arrow.clockwise")}
            }
            if m.skipped>0 {ScanAccess(m:m)}
            HStack(spacing:16){
            if items.isEmpty {ContentUnavailableView("Ingen treff",systemImage:"magnifyingglass")}
            else {
                ScrollView {
                    LazyVStack(spacing:0) {
                        ForEach(items){e in
                            HStack(spacing:10) {
                                if e.allowed || (m.area == .cloud && e.evictable) {
                                    Toggle("",isOn:Binding(get:{m.selected.contains(e.url)},set:{on in if on {m.selected.insert(e.url)} else {m.selected.remove(e.url)}})).labelsHidden().toggleStyle(.checkbox)
                                } else {Image(systemName:"eye").opacity(0.5)}
                                Image(nsImage:NSWorkspace.shared.icon(forFile:e.url.path)).resizable().frame(width:28,height:28)
                                VStack(alignment:.leading,spacing:3){
                                    Text(e.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                                    Text(e.group+"  ·  "+(e.detail.isEmpty ? e.url.deletingLastPathComponent().path:e.detail)).lineLimit(1).truncationMode(.middle).font(.caption).opacity(0.62)
                                }
                                Spacer()
                                if e.size>0 {Text(bytes(e.size)).monospacedDigit()}
                                if e.group=="ClamAV-funn",Vault().contains(e.url) {Isolate(m:m,item:e)}
                                if [.cloud,.files,.lens].contains(m.area) && !e.url.hasDirectoryPath {Button{preview=e.url}label:{Image(systemName:"eye")}.help("Hurtigvisning kan laste ned skyfiler")}
                                if e.group=="Installerte apper"{RelatedItems(m:m,app:e)}
                                if e.group=="Lignende bilder" || e.group=="Duplikater" {CompareFiles(item:e)}
                                if m.area == .cloud {CloudAction(item:e,m:m)}
                                if m.area == .lens || (m.area == .cloud && e.url.hasDirectoryPath) {Button{drill(e)}label:{Image(systemName:"chevron.right")}}
                                if e.group != "Prosesser" {
                                    Button{reveal(e.url)}label:{Image(systemName:"magnifyingglass")}.help("Vis i Finder")
                                }
                            }.padding(12).background(m.selected.contains(e.url) ? m.area.tint.opacity(0.17):.clear,in:RoundedRectangle(cornerRadius:12)).help(e.url.path+"\n"+e.detail).background(.white.opacity(m.selected.contains(e.url) ? 0.1:0))
                            Divider()
                        }
                    }
                }.frame(maxWidth:.infinity).background(.black.opacity(0.16),in:RoundedRectangle(cornerRadius:14))
            }
            }
            HStack{
                if m.filter=="Duplikater" {Button("Velg viste kopier"){m.selected.formUnion(items.filter(\.allowed).map(\.url))}}
                if !m.selected.isEmpty {Button("Fjern valg"){m.selected=[]}}
                Spacer()
                if m.area == .speed {Button("Aktivitetsmonitor"){openLink("file:///System/Applications/Utilities/Activity%20Monitor.app")}}
                else if m.area == .guarding {Button("Administrer tilganger"){openLink("x-apple.systempreferences:com.apple.preference.security")}}
                else if m.area == .cloud {Text(String(m.selected.count)+" valgt i iCloud").opacity(0.7);CloudReview(m:m)}
                else {
                    Text("\(m.selected.count) valgt • "+bytes(m.picked.reduce(0){$0+$1.size}))
                    Button("Gå gjennom"){m.reviewing=true}.buttonStyle(.borderedProminent).tint(.teal).disabled(m.selected.isEmpty).controlSize(.large)
                }
            }
        }.quickLookPreview($preview).padding(.horizontal,26).padding(.bottom,24).frame(maxHeight:.infinity)
    }
    func drill(_ e:Entry){
        if (try? e.url.resourceValues(forKeys:[.isDirectoryKey]))?.isDirectory==true {if m.area == .cloud {m.openCloud(e.url)} else {m.lens=e.url;m.scan()}} else {preview=e.url}
    }
}
struct Review:View {
    @State private var checking=false
    @State private var result=""
    private func checkSelection() {
        checking=true
        let items=m.cleanupPlan
        Task {
            let failed=await Task.detached {
                items.compactMap { item -> String? in
                    do {try item.preflight(); return nil} catch {return item.name}
                }
            }.value
            result=failed.isEmpty ? "Kontrollert \(items.count) valg. Ingen filer flyttet." :
                "\(failed.count) feilet • "+failed.prefix(3).joined(separator:", ")+". Ingen filer flyttet."
            checking=false
        }
    }
    @ObservedObject var m:Model
    var body:some View {
        if m.moving {
            CleanupProgress(processed:m.moved,total:m.moveQueue.count,name:m.moveQueue.dropFirst(m.moved).first?.name ?? "",stopping:m.stopAfterItem){
                m.stopAfterItem=true
            }.interactiveDismissDisabled()
        } else {
        VStack(alignment:.leading,spacing:16){
            Text("Flytte \(m.picked.count) til papirkurven?").font(.title.bold())
            Text("Kontroller alle stiene og lukk berørte apper. Valgene kan omfatte innstillinger og personlige filer. Endringer i synkroniserte mapper kan gjelde på alle enheter.")
            let originals=m.selectedOriginals
            if !originals.isEmpty {
                HStack{
                    Label("Utvalget inneholder originaler til duplikater.",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Spacer()
                    Button("Behold originalene"){m.selected.subtract(originals)}
                }
            }
            List(m.picked){e in HStack{Text(e.url.path).textSelection(.enabled);Spacer();Button("Angre valg"){m.selected.remove(e.url)}}}
            if !result.isEmpty {Text(result).lineLimit(2).font(.callout)}
            HStack{Button("Avbryt"){m.reviewing=false}.keyboardShortcut(.cancelAction);Spacer()
                Button(checking ? "Kontrollerer …":"Prøvekjør"){checkSelection()}
                    .disabled(m.selected.isEmpty || !originals.isEmpty)
                Button("Flytt til papirkurven",role:.destructive){m.trash()}.disabled(m.selected.isEmpty || !originals.isEmpty)
            }
        }.padding(24).frame(width:650,height:440)
            .disabled(checking).interactiveDismissDisabled(checking)
            .onChange(of:m.selected){result=""}
        }
    }
}
