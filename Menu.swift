import SwiftUI


@MainActor enum FX {
    static var playing=[String:NSSound]()
    static var last=Date.distantPast
    static func play(_ key:String){
        let settings=UserDefaults.standard
        guard settings.object(forKey:"effects") as? Bool != false,
              let u=Bundle.main.url(forResource:key,withExtension:"wav") else{return}
        if key=="tap" && Date().timeIntervalSince(last)<0.12{return}
        last=Date()
        if playing[key]==nil {playing[key]=NSSound(contentsOf:u,byReference:false)}
        guard let sound=playing[key] else{return}
        sound.stop()
        sound.volume=Float(settings.object(forKey:"volume") as? Double ?? 0.27)*(key=="tap" ? 0.44:1)
        sound.play()
    }
}
struct Reading {
    var cpu=0.0,ram:Int64=0,free:Int64=0,total:Int64=0
    var active:Int64=0,wired:Int64=0,compressed:Int64=0
    var swap:Int64?
    var fan=FanReading(),battery=BatteryHealth()
    var monitor=DeviceMetrics()
    var externalPower=false
    var charge="–",power="Ingen batteridata"
    var appIcons=[Int32:NSImage]()
    var apps=[(String,Double,Int64,Int32)]()
    var received=KlarMeter(),sent=KlarMeter()
    var network=(Int64(0),Int64(0))
    var networkRate:String?
    var devices=[URL]()
    var volumes=[URL:KlarCapacity]()
    var storage=KlarCapacity()
    var networkDetails=[String]()
    var memory:Double {Double(ram)/Double(ProcessInfo.processInfo.physicalMemory)}
    let instant=ProcessInfo.processInfo.systemUptime
    var processTicks=[Int32:UInt64]()
    var counters=[String:(UInt64,UInt64)]()
    static func read(previous:Self?=nil)->Self {
        var s=Reading()
        let a=try? fm.attributesOfFileSystem(forPath:home.path)
        s.free=(a?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        s.total=(a?[.systemSize] as? NSNumber)?.int64Value ?? 0
        s.storage=previous?.storage ?? KlarCapacity()
        klar_capacity(&s.storage,s.free,s.total)
        s.readNative(previous:previous)
        s.battery=BatteryHealth.read();s.fan=FanReading.read()
        s.updateEnergy()
        s.monitor=DeviceMetrics(previous:previous,reading:s)
        var swap=xsw_usage()
        var length=MemoryLayout.size(ofValue:swap)
        if sysctlbyname("vm.swapusage",&swap,&length,nil,0)==0 {s.swap=Int64(swap.xsu_used)}
        s.devices=(fm.mountedVolumeURLs(includingResourceValuesForKeys:[.volumeIsInternalKey,.volumeAvailableCapacityKey],options:.skipHiddenVolumes) ?? []).compactMap{u in
            guard let v=try? u.resourceValues(forKeys:[.volumeIsInternalKey,.volumeAvailableCapacityKey]),v.volumeIsInternal==false,v.volumeAvailableCapacity != nil else{return nil}
            var stats=KlarCapacity()
            if let info=try? u.resourceValues(forKeys:[.volumeTotalCapacityKey]),let total=info.volumeTotalCapacity,let free=v.volumeAvailableCapacity {
                klar_capacity(&stats,Int64(free),Int64(total))
            }
            s.volumes[u]=stats
            return u
        }
        return s
    }
}
struct MenuContent:View {
    @ObservedObject var m:Model
    @Environment(\.dismiss) var closeMenu
    @Environment(\.accessibilityReduceMotion) var reduced
    @AppStorage("effects") var effects=true
    @AppStorage("watch") var watch=false
    @AppStorage("klarMetricsHome") private var metricsHome=true
    @AppStorage("statusCPU") var statusCPU=false
    @State var options=false
    @State var part:Int?
    var narrow=false
    var detailRight=false
    var resize:((Bool)->Void)?
    @State private var wide=false
    @State private var transitionTask:Task<Void,Never>?
    @State var data=Reading()
    var initialBattery:BatteryHealth?
    @State var thermal=[Int]()
    @State var loadHistory=[Load]()
    @State var chip=ProcessorSample.chip
    @State private var showCounters=false
    @State var traffic=[(Double,Double)]()
    var rates:String {data.networkRate ?? "Måler …"}
    let titles=[(try? home.resourceValues(forKeys:[.volumeNameKey]))?.volumeName ?? "Lagring","Minne","Batteri","CPU","Nettverk","Eksterne disker"]
    let icons=["internaldrive.fill","memorychip","battery.75percent","cpu","wifi","externaldrive.fill"]
    init(m:Model,initial:Reading=Reading(),narrow:Bool=false,expanded:Int?=nil,initialVersion:String="Kontrollerer ClamAV …",samples:[Load]=[],battery:BatteryHealth?=nil,networkSamples:[(Double,Double)]=[],memorySamples:[Double]=[]){
        self.narrow=narrow
        _memoryHistory=State(initialValue:Array(memorySamples.suffix(40)))
        _traffic=State(initialValue:Array(networkSamples.suffix(40)))
        initialBattery=battery
        _loadHistory=State(initialValue:samples)
        _part=State(initialValue:expanded)
        _wide=State(initialValue:expanded != nil)
        _version=State(initialValue:initialVersion)
        care=m.memoryCare
        self.m=m;_data=State(initialValue:initial)
    }
    @State private var memoryHistory=[Double]()
    var advice:HealthAdvice {HealthAdvice.read(data,loadHistory,thermal.last ?? 0)}
    var values:[String] {
        data.total==0 ? Array(repeating:"…",count:6):[bytes(data.free)+" ledig",bytes(data.ram)+" i bruk",data.charge,loadHistory.last.map{"Belastning \(Int($0.busy.rounded())) %"} ?? "Måler …",rates,"\(data.devices.count) tilkoblet"]
    }
    func launch(_ a:Area?=nil,scan:Bool=false){
        if let a,!m.done && !m.moving && !m.reviewing && m.selected.isEmpty && m.stage==nil {m.switchArea(a);if scan && !m.done && m.stage==nil {m.scan()}}
        closeMenu();StatusIcon.current?.dismiss()
        StatusIcon.showMain?();NSApp.activate(ignoringOtherApps:true)
    }
    @State private var hot:Int?
    @State private var version="Kontrollerer ClamAV …"
    @State private var testing=false
    @State private var testResult=""
    @State private var askTest=false
    @ObservedObject private var care:MemoryCare
    func shortcut(_ i:Int){
        if i==0 {launch(.clean,scan:true)}
        if i==1 {
            if part != 1 {togglePanel(1)}
            if !care.busy {care.confirm=true}
        }
        if i==4 {
            if part != 4 {togglePanel(4)}
            askTest=true
        }
    }

    var menuBackground:some View {
        ZStack {
            LinearGradient(colors:[Color(0x251264),Color(0x130a3c),Color(0x02001e)],startPoint:.topLeading,endPoint:.bottomTrailing)
            RadialGradient(colors:[Color(0x3955e9).opacity(0.23),.clear],center:.topLeading,startRadius:0,endRadius:360)
            RadialGradient(colors:[Color(0x62259e).opacity(0.39),.clear],center:UnitPoint(x:1,y:0.42),startRadius:0,endRadius:445)
        }
    }
    var header:some View {
        HStack {
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:4){Text("Mac-status");Text(advice.title).foregroundStyle(advice == .normal ? Color.mint:Color.yellow)}.font(.system(size:17,weight:.semibold))
                Text(chip+" · macOS "+String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)).font(.caption).opacity(0.72)
            }
            Spacer()
            MacGlyph()
        }.padding(.horizontal,10).padding(.vertical,7)
    }
    var protection:some View {
        Button{togglePanel(6)}label:{
            VStack(alignment:.leading,spacing:7){
                HStack{
                    Image(systemName:watch && m.watchStatus.hasPrefix("Overvåker") ? "checkmark.shield.fill":"shield.fill").font(.title2).foregroundStyle(watch && m.watchStatus.hasPrefix("Overvåker") ? Color.mint:Color(0xcdbbf2))
                    TimelineView(.periodic(from:.now,by:1)) { _ in
                        Text(ResidentAV.loadStatus).fontWeight(.semibold).lineLimit(1)
                    }.help("ClamAV • Status for virusdatabasen")
                    Spacer()
                    Text(version.components(separatedBy:"·").last ?? version).font(.caption).opacity(0.76)
                }
                Text(m.watchStatus).font(.callout).help(version)
                Text("Sist sjekket • "+m.lastCheck).font(.caption).lineLimit(2).opacity(0.65)
            }.padding(10).frame(maxWidth:.infinity,alignment:.leading).frame(minHeight:80)
                .background(part==6 ? Color(0x342080):Color.white.opacity(0.105),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).stroke(part==6 ? Color(0x7278ff):.clear,lineWidth:2))
        }
    }
    func setWidth(_ open:Bool){
        resize?(open)
        wide=open
    }
    func togglePanel(_ i:Int){
        FX.play("tap")
        transitionTask?.cancel()
        let closing=part==i
        if reduced {part=closing ? nil:i;setWidth(!closing);return}
        if closing {
            withAnimation(.easeOut(duration:0.14)){part=nil}
            transitionTask=Task { @MainActor in
                try? await Task.sleep(for:.milliseconds(145))
                guard !Task.isCancelled,part==nil else{return}
                setWidth(false)
            }
        } else {
            let opening = !wide
            setWidth(true)
            transitionTask=Task { @MainActor in
                if opening {await Task.yield()}
                guard !Task.isCancelled else{return}
                withAnimation(.timingCurve(0.2,0.78,0.25,1,duration:opening ? 0.245:0.18)){part=i}
            }
        }
    }
    @ViewBuilder func detailPanel(_ id:Int)->some View {
        if id==8 {LiveMonitor(data:data,close:{togglePanel(8)})}
        else if id==7 {HealthPanel(data:data,advice:advice,cpu:loadHistory,memory:memoryHistory,select:togglePanel)}
        else if id==6 {GuardPanel(m:m,version:version,close:{togglePanel(6)},show:{launch(.guarding)})}
        else {panel(id)}
    }
    func tile(_ i:Int)->some View {
        let selected=part==i
        let readings=[data.storage.fraction*100,data.memory*100,Double(data.charge.split(separator:" ").first ?? "") ?? -1,data.cpu]
        let level=i<4 ? klar_gauge(readings[i],UInt32(i)):0
        return ZStack(alignment:.bottomTrailing){
            Button{togglePanel(i)}label:{
            HStack(alignment:.top,spacing:9){
                Prism(kind:level==2 ? 2:level==1 ? 3:[6,4,1,8,5,7][i],symbol:icons[i],size:23)
                VStack(alignment:.leading,spacing:4){
                    HStack(spacing:4){
                        Text(titles[i]).fontWeight(.medium).lineLimit(1)
                        Spacer(minLength:0)
                        if i==0 && data.storage.total>0 {
                            Text(data.storage.fraction,format:.percent.precision(.fractionLength(0))).font(.caption.monospacedDigit()).foregroundStyle(data.storage.deficit>0 ? Color(0xffcf81):.white)
                        }
                        if i==2 {Text(data.charge).font(.caption).monospacedDigit()}
                    }
                    Text(values[i]).font(.system(size:i==4 ? 11:12)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.86).opacity(0.76).contentTransition(.numericText())
                    if i<2 {
                        Spacer(minLength:1)
                        Color.clear.frame(height:14)
                    }
                }
            }.padding(11).frame(maxWidth:.infinity,minHeight:i<2 ? 75:i<4 ? 56:i==4 ? 86:56,maxHeight:i<2 ? 75:i<4 ? 56:i==4 ? 86:56,alignment:.topLeading)
            .background(selected ? Color(0x342080):Color.white.opacity(hot==i ? 0.155:0.092),in:RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).stroke(selected ? Color(0x7278ff):.white.opacity(0.065),lineWidth:selected ? 2:0.7))
            .shadow(color:selected ? .indigo.opacity(0.33):.clear,radius:5)
            .scaleEffect(hot==i && !reduced ? 1.012:1)
            }
            if i<2 || i==4 {
                Button{shortcut(i)}label:{
                    Text(i==0 ? "Rydd opp":i==1 ? (care.busy ? "Måler …":"Frigjør …"):"Test hastighet")
                        .foregroundStyle(Color(0xaedbff)).font(.system(size:13,weight:.medium))
                        .padding(.horizontal,12).padding(.vertical,9).contentShape(Rectangle())
                }.help(i==0 ? "Skann etter hurtigbuffer og logger":i==1 ? "Frigjør systemets filbuffer uten å lukke apper":"Bekreft før nettverkstesten starter")
            }
        }.onHover{over in withAnimation(reduced ? nil:.spring(duration:0.23,bounce:0.06)){hot=over ? i:nil}}
    }
    var suggestion:some View {
        VStack(alignment:.leading,spacing:9){
            Text("Dagens anbefaling").font(.system(size:15,weight:.medium)).padding(.leading,6)
            HStack(alignment:.top,spacing:14){
                DisplayArt().scaleEffect(0.105).frame(width:37,height:33)
                VStack(alignment:.leading,spacing:5){
                    Text(advice.headline).fontWeight(.semibold)
                    Text(advice.explanation).font(.callout).opacity(0.7).fixedSize(horizontal:false,vertical:true)
                    Button(m.done ? "Vis resultater":m.stage != nil ? "Vis skanning":advice.action){
                        if m.done || m.stage != nil {launch();return}
                        switch advice {
                        case .normal:launch(.smart,scan:true)
                        case .disk:launch(.lens)
                        case .ram:togglePanel(1)
                        case .cpu,.heat:togglePanel(3)
                        case .battery:togglePanel(2)
                        }
                    }.buttonStyle(.bordered).frame(maxWidth:.infinity,alignment:.trailing)
                }
            }.padding(9).frame(maxWidth:.infinity,minHeight:100).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:13))
        }.padding(.top,4)
    }
    var body:some View {
        HStack(alignment:.top,spacing:0){
            if wide && (!detailRight || narrow) {sideDetail}
            if !wide || !narrow {mainColumn}
            if wide && detailRight && !narrow {sideDetail}
        }.frame(height:676).background(menuBackground)
        .onDisappear{transitionTask?.cancel()}.modifier(MemoryConfirmation(care:care))
        .background(MenuDismiss{closeMenu();StatusIcon.current?.dismiss()})
        .foregroundStyle(.white).font(.system(size:13,weight:.regular)).buttonStyle(.plain).preferredColorScheme(.dark).task{await collect()}
    }
    var sideDetail:some View {
                ZStack {
                    if let part {
                        detailPanel(part).id(part).frame(width:420,height:676,alignment:.top)
                            .transition(.asymmetric(insertion:.offset(x:18).combined(with:.opacity),removal:.offset(x:-6).combined(with:.opacity)))
                    }
                }.frame(width:420,height:676).clipped().background(menuBackground)
                .overlay(alignment:detailRight ? .leading:.trailing){Rectangle().fill(.white.opacity(0.16)).frame(width:1)}
    }
    var mainColumn:some View {
            VStack(spacing:7){
                if metricsHome {
                    MeasureViewport {
                        VStack(spacing:9) {
                            if let version=m.availableVersion {
                                Button("Oppdater Klar til "+version){openUpdates()}.foregroundStyle(.mint).monitorCard(.mint)
                            }
                            LiveMonitor(data:data,close:{},embedded:true,select:togglePanel)
                            protection
                            HStack(spacing:9){tile(5);Button("Mac-status"){togglePanel(7)}.monitorCard(.purple)}
                            if !m.background.isEmpty {BackgroundScanLink(m:m){launch()}}
                            if m.stage != nil || m.done || m.moving {ScanActivity(m:m){launch()}}
                            else if m.background.isEmpty {suggestion}
                        }.padding(2)
                    }.frame(height:605)
                } else {
                Button{togglePanel(7)}label:{header.padding(.vertical,0).contentShape(Rectangle())}
                    .background(part==7 ? Color(0x342080):.clear,in:RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).stroke(part==7 ? Color(0x7278ff):.clear,lineWidth:2))
                    .help("Vis Mac-status")
                protection
                VStack(spacing:7){
                    HStack(spacing:9){tile(0);tile(1)}
                    Button{togglePanel(2)}label:{
                        PowerCard(data:data).padding(.horizontal,13).frame(width:398,height:98)
                        .background(part==2 ? Color(0x342080):Color.white.opacity(0.10),in:RoundedRectangle(cornerRadius:13))
                        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(part==2 ? Color(0x858cff):.white.opacity(0.08),lineWidth:part==2 ? 2:1))
                    }.help("Batteri og lader")
                    HStack(spacing:9){tile(3);tile(5)}
                    HStack(alignment:.top,spacing:9){
                        tile(4)
                        VStack(spacing:8){
                            VStack(alignment:.leading,spacing:4){
                                Button{togglePanel(8)}label:{
                                    HStack(spacing:6){
                                        Image(systemName:"fanblades.fill").foregroundStyle(.mint)
                                        Text(data.fan.rpm>=0 ? "\(data.fan.rpm) RPM":"Systemoversikt").monospacedDigit()
                                        Spacer()
                                        if data.fan.limit>0 && data.fan.rpm>=0 {Text("\(min(100,Int(data.fan.rpm)*100/Int(data.fan.limit))) %").font(.caption)}
                                        Image(systemName:"waveform.path.ecg")
                                    }.contentShape(Rectangle())
                                }.help("Systemoversikt").accessibilityLabel("Systemoversikt")
                                if data.fan.rpm>=0 {FanButtons(compact:true)}
                            }.padding(.horizontal,9).frame(maxWidth:.infinity,minHeight:86)
                            .background(part==8 ? Color(0x342080):Color.white.opacity(0.10),in:RoundedRectangle(cornerRadius:12))
                            .overlay(RoundedRectangle(cornerRadius:12).stroke(part==8 ? Color(0x7278ff):.white.opacity(0.09),lineWidth:part==8 ? 2:0.7))
                        }.frame(maxWidth:.infinity)
                    }
                }
                Group{
                    if !m.background.isEmpty {BackgroundScanLink(m:m){launch()}}
                    if m.stage != nil || m.done || m.moving {ScanActivity(m:m){launch()}.transition(.opacity)}
                    else if m.background.isEmpty {suggestion.transition(.opacity)}
                }.animation(reduced ? nil:.easeOut(duration:0.22),value:m.stage != nil)
                }
                HStack{
                    Button{
                        if let part {togglePanel(part)}
                        withAnimation(reduced ? nil:.easeInOut(duration:0.2)){metricsHome.toggle()}
                    }label:{
                        Label(metricsHome ? "Snarveier":"Målinger",systemImage:metricsHome ? "square.grid.2x2":"chart.bar.fill")
                            .font(.caption.bold()).padding(6).background(.white.opacity(0.1),in:Capsule())
                    }
                    Button{launch(.smart)}label:{DisplayArt().scaleEffect(0.056).frame(width:26,height:26).background(.white.opacity(0.14),in:RoundedRectangle(cornerRadius:6))}.help("Smart pleie")
                    Spacer();Button("Åpne Klar"){launch()};Spacer()
                    Button{options.toggle();FX.play("tap")}label:{Image(systemName:"gearshape.fill").frame(width:26,height:26).background(.white.opacity(0.14),in:RoundedRectangle(cornerRadius:6))}.popover(isPresented:$options){
                        VStack(alignment:.leading,spacing:14){
                        Toggle("CPU i menylinjen",isOn:$statusCPU).toggleStyle(.switch).onChange(of:statusCPU){StatusIcon.current?.apply()}
                        Button("Se etter oppdateringer …"){openUpdates()}
                        Toggle("Lydeffekter",isOn:$effects).toggleStyle(.switch)
                        Button("Innstillinger"){options=false;StatusIcon.current?.dismiss();StatusIcon.settings?();NSApp.activate(ignoringOtherApps:true)}
                        Button("Vis aktivitet"){launch(.history)}
                        Button("Avslutt Klar"){NSApp.terminate(nil)}
                    }.padding()
                    }
                }.padding(.top,4)
            }.frame(width:398).padding(11)
    }
    func openUpdates(){
        options=false;closeMenu();StatusIcon.current?.dismiss()
        StatusIcon.updates?();NSApp.activate(ignoringOtherApps:true)
    }
    func collect() async {
            let versionTask=Task.detached(priority:.utility){Shield.version}
            Task {version=await versionTask.value}
            var lastTicks=ProcessorSample.read()
            repeat {
                let prior=data
                var fresh=await Task.detached{Reading.read(previous:prior)}.value
                if Task.isCancelled {return}
                thermal=Array((thermal+[ProcessInfo.processInfo.thermalState.rawValue]).suffix(25))
                if let ticks=ProcessorSample.read() {
                    if let prev=lastTicks,let sample=ticks.load(since:prev){
                        fresh.cpu=sample.busy
                        loadHistory=Array((loadHistory+[sample]).suffix(40))
                    }
                    lastTicks=ticks
                }
                fresh.cpu=loadHistory.last?.busy ?? 0
                if fresh.networkRate != nil && !fresh.counters.isEmpty {
                    traffic=Array((traffic+[(Double(fresh.network.0),Double(fresh.network.1))]).suffix(40))
                } else {traffic.removeAll()}
                withAnimation(reduced ? nil:.easeOut(duration:0.28)){
                    memoryHistory=Array((memoryHistory+[fresh.memory*100]).suffix(40))
                    data=fresh
                }
                try? await Task.sleep(for:.seconds(ProcessInfo.processInfo.isLowPowerModeEnabled ? 4:2))
            } while !Task.isCancelled
    }
    func metric(_ name:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:8){
            Text(name).opacity(0.75)
            Text(value).font(.title3.bold())
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:13))
    }
    func panel(_ i:Int)->some View {
        VStack(alignment:.leading,spacing:14){
            HStack{Text(i==3 ? chip:titles[i]).font(.system(size:17,weight:.semibold));Spacer();Button{togglePanel(i)}label:{Image(systemName:"xmark.circle.fill")}}
            if i==3 {CPUPlot(history:loadHistory);ProcessorCards(levels:thermal,cores:ProcessInfo.processInfo.activeProcessorCount)}
            else if i==1 {MemoryPlot(data:data);MemoryRelief(care:care)}
            else if i==0 {DiskPlot(data:data)}
            else if i==2 {BatteryPanel(data:data,facts:initialBattery)}
            else if i==4 {
                HStack(spacing:10){
                    TrafficCard(meter:data.received,incoming:true,ready:!traffic.isEmpty)
                    TrafficCard(meter:data.sent,incoming:false,ready:!traffic.isEmpty)
                }
                NetworkPlot(history:traffic)
            } else {Text(values[i]).font(.title.bold())}
            if i==1 || i==3 {
                if i==1 {HStack {
                    metric("Oppetid","\(Int(ProcessInfo.processInfo.systemUptime/3600)) t")
                    metric(i==1 ? "Fysisk minne":"Prosessorkjerner",i==1 ? bytes(Int64(ProcessInfo.processInfo.physicalMemory)):String(ProcessInfo.processInfo.activeProcessorCount))
                }}
                HStack{Text("Størst forbruk").font(.system(size:15,weight:.medium)).opacity(0.84);Spacer();Button("Vis alle"){launch(.speed,scan:true)}.foregroundStyle(Color(0xb1d5ff))}.padding(.top,i==3 ? 14:6)
                HStack {Text("Program");Spacer();Text(i==3 ? "CPU, %":"Minne").padding(.trailing,i==3 ? 72:8)}.foregroundStyle(.secondary).font(.caption)
                let sorted=data.apps.sorted{i==1 ? $0.2>$1.2:$0.1>$1.1}
                ForEach(Array(sorted.prefix(5).enumerated()),id:\.offset){_,app in
                    HStack{
                        let running=i==3 ? NSRunningApplication(processIdentifier:app.3):nil
                        if let icon=data.appIcons[app.3] {Image(nsImage:icon).resizable().frame(width:19,height:19)}
                        Text(app.0).font(.system(size:12)).lineLimit(1)
                        Spacer()
                        Text(i==1 ? bytes(app.2):app.1.formatted(.number.precision(.fractionLength(1)))).monospacedDigit()
                        Group {if i==3,let running,running.activationPolicy == .regular,running != NSRunningApplication.current,running.bundleIdentifier != "com.apple.finder" {
                            RequestQuit(app:running).id(app.3)
                        } else {Color.clear}}.frame(width:i==3 ? 54:0)
                    }.frame(height:19)
                }

            } else if i==0 {
                StorageActions(scan:{launch(.clean,scan:true)},lens:{launch(.lens)})
            }
            else if i==4 {
                Text("Overført mens menyen er åpen").font(.headline)
                HStack{
                    metric("Mottatt",bytes(data.received.total))
                    metric("Sendt",bytes(data.sent.total))
                }.monospacedDigit().contentTransition(.numericText())
                HStack {
                    Text("Tellere per grensesnitt").font(.headline)
                    Spacer()
                    if data.networkDetails.count>2 {
                        Button("Vis alle"){showCounters=true}.foregroundStyle(Color(0xb1d5ff))
                            .popover(isPresented:$showCounters) {
                                ScrollView{VStack(alignment:.leading,spacing:10){
                                    ForEach(data.networkDetails,id:\.self){Text($0).monospacedDigit()}
                                }.padding()}.frame(width:315,height:200)
                            }
                    }
                }
                VStack(alignment:.leading,spacing:5){
                    if data.networkDetails.isEmpty {Text("Ingen tilgjengelige målinger")}
                    ForEach(Array(data.networkDetails.prefix(2)),id:\.self){Text($0).monospacedDigit()}
                }.frame(maxWidth:.infinity,alignment:.leading)
                Text("Wi-Fi og Ethernet måles mens menyen er åpen.").opacity(0.72)
                Button(testing ? "Måler …":"Test hastighet"){askTest=true}.buttonStyle(.bordered).disabled(testing)
                .confirmationDialog("Kjøre Apples nettverkstest?",isPresented:$askTest,titleVisibility:.visible){
                    Button("Start test"){testing=true;testResult=""
                        Task {
                            let r=await Task.detached{LocalResult.run("/usr/bin/networkQuality",[])}.value
                            testResult=r.output;testing=false
                        }
                    }
                }message:{Text("Testen sender og mottar data over internett og kan bruke mye mobildata.")}
                if !testResult.isEmpty {ScrollView{Text(testResult).textSelection(.enabled)}.frame(minHeight:45)}
            }
            else if i==5 {
                if data.devices.isEmpty {Text("Ingen eksterne volumer er montert.")}
                ScrollView {ForEach(data.devices,id:\.self){VolumeRow(disk:$0,stats:data.volumes[$0] ?? KlarCapacity()).padding(.vertical,6)}}
                Button("Åpne i Finder"){NSWorkspace.shared.open(URL(fileURLWithPath:"/Volumes"))}.buttonStyle(.bordered)
            }
            Spacer()
        }.padding(18).frame(maxWidth:.infinity,maxHeight:676,alignment:.topLeading)
    }
}
struct RequestQuit:View {
    let app:NSRunningApplication
    @State var confirm=false
    var body:some View {
        Button("Avslutt"){confirm=true}.font(.caption).foregroundStyle(Color(0xbab8ff))
            .confirmationDialog("Be "+(app.localizedName ?? "appen")+" om å avslutte?",isPresented:$confirm,titleVisibility:.visible){
                Button("Avslutt"){if !app.isTerminated {_ = app.terminate()}}
            }message:{Text("Lagre arbeidet ditt først. Klar bruker vanlig avslutning.")}
    }
}

// ImageRenderer cannot draw the AppKit scroll view. Render the same content at the top offset for snapshots.
private struct MeasureViewport<Content:View>:View {
    @ViewBuilder let content:()->Content
    var body:some View {
        if CommandLine.arguments[0].hasSuffix("/check"){
            content().fixedSize(horizontal:false,vertical:true).frame(height:605,alignment:.top).clipped()
        } else { ScrollView {content()} }
    }
}
