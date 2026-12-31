import SwiftUI

struct VitalGrid:View {
    let data:Reading
    @State private var hover:Int?
    @AppStorage("plotHeat") private var heat=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    var select:((Int)->Void)?
    var v:DeviceMetrics {data.monitor}
    func degree(_ n:Double)->String {n<0 ? "–":String(Int(n.rounded()))+" °C"}
    func percent(_ n:Double?)->String {n.map{String(Int($0.rounded()))+" %"} ?? "–"}
    @ViewBuilder func card<Plot:View>(_ id:Int,_ title:String,_ icon:String,_ tint:Color,_ badge:String,_ value:String,_ foot:String,@ViewBuilder plot:()->Plot)->some View{
        let content = VStack(alignment:.leading,spacing:6){
            HStack(spacing:5){
                Prism(kind:[3:7,8:3,1:4,0:6,4:5][id] ?? 0,symbol:icon,size:19)
                Text(title).bold()
                Spacer()
                Text(badge).font(.caption).padding(.horizontal,5).padding(.vertical,3).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:5))
            }
            Text(value).font(.system(size:22,weight:.bold,design:.rounded))
                .contentTransition(reduced ? .identity:.numericText())
            plot().frame(height:21)
            Text(foot).font(.caption).opacity(0.79)
        }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity).frame(height:select == nil ? 99:91).monitorCard(tint)
        if let select {
            Button {select(id)} label:{content.contentShape(Rectangle())}.help("Vis detaljer for "+title)
                .overlay(RoundedRectangle(cornerRadius:16).stroke(tint.opacity(hover==id ? 0.64:0),lineWidth:1.2).allowsHitTesting(false))
                .scaleEffect(hover==id && !reduced ? 1.012:1)
                .onHover{ inside in
                    if inside {hover=id} else if hover==id {hover=nil}
                }.animation(reduced ? nil:.spring(duration:0.22,bounce:0.12),value:hover)
        } else {content}
    }
    func chart(_ series:[Double],_ tint:Color,_ scale:Double=100)->some View{
        Canvas{ctx,size in
            guard !series.isEmpty else{return}
            let sizeNeeded=(series.count-1)*4+1
            var curve=[Double](repeating:0,count:sizeNeeded)
            guard klar_plot(series,series.count,max(1,scale),&curve,sizeNeeded)>0 else{return}
            var line=Path()
            for (i,n) in curve.enumerated(){
                let x=CGFloat(i)*size.width/CGFloat(max(1,curve.count-1))
                let y=size.height*(1-n)
                if i==0 {line.move(to:CGPoint(x:x,y:y))} else {line.addLine(to:CGPoint(x:x,y:y))}
            }
            if series.count > 1 {
                var area=line
                area.addLine(to:CGPoint(x:size.width,y:size.height))
                area.addLine(to:CGPoint(x:0,y:size.height))
                area.closeSubpath()
                ctx.fill(area,with:.linearGradient(Gradient(colors:[tint.opacity(0.32),tint.opacity(0.015)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
            }
            ctx.stroke(line,with:.color(tint),lineWidth:1.6)
            if let n=curve.last {
                let x=curve.count==1 ? 2:size.width-2
                ctx.fill(Path(ellipseIn:CGRect(x:x-2,y:size.height*(1-n)-2,width:4,height:4)),with:.color(tint))
            }
        }
    }
    func badge(_ text:String)->some View {
        Text(text).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal,6).padding(.vertical,3).background(.white.opacity(0.105),in:RoundedRectangle(cornerRadius:5))
    }
    var summary:some View{
        let time=Int(ProcessInfo.processInfo.systemUptime/3600)
        let os=ProcessInfo.processInfo.operatingSystemVersion
        return VStack(alignment:.leading,spacing:7){
            HStack{
                Image(systemName:"sun.max.fill").font(.title2).foregroundStyle(v.score >= 0 && v.score < 60 ? Color.pink:.orange)
                Text(v.score<0 ? "–":String(v.score)).font(.system(size:29,weight:.bold,design:.rounded))
                Text(v.score<0 ? "Måler …":v.score>=80 ? "Veldig bra":v.score>=60 ? "Bra":"Høy belastning").font(.headline)
                Spacer()
                Button {withAnimation(reduced ? nil:.easeInOut(duration:0.2)){heat.toggle()}} label:{
                    Image(systemName:heat ? "chart.bar.fill":"thermometer.medium").frame(width:26,height:24)
                        .background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:7))
                }.help(heat ? "Vis prosessorbruk":"Vis temperaturhistorikk")
                Button("macOS ↗"){openLink("x-apple.systempreferences:com.apple.Software-Update-Settings.extension")}.font(.caption).foregroundStyle(.mint)
            }
            HStack{
                badge(ProcessorSample.chip)
                Spacer()
                badge("macOS \(os.majorVersion).\(os.minorVersion)")
                Spacer()
                badge("Oppetid \(time/24) d \(time%24) t")
            }.font(.callout).opacity(0.83)
        }.help("Klar-poeng fra 0 til 100 basert på CPU, minnebruk, diskplass og varmebelastning.")
    }
    var body:some View{
        VStack(spacing:9){
            summary
            HStack(spacing:9){
                card(3,"CPU","cpu",.cyan,heat ? percent(v.cpu):degree(v.cpuTemp),heat ? degree(v.cpuTemp):percent(v.cpu),heat ? "CPU · temperatur":"\(v.cores.count) kjerner"){
                    if heat {chart(v.cpuHeat,.cyan,110)} else {
                    HStack(alignment:.bottom,spacing:3){
                        ForEach(v.coreUsage.indices,id:\.self){i in
                            RoundedRectangle(cornerRadius:2).fill((i<6 ? Color.cyan:Color.mint).gradient).frame(height:max(2,21*v.coreUsage[i]/100))
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.bottom)
                    }
                }
                card(8,"GPU","display",.orange,heat ? percent(v.gpu):degree(v.gpuTemp),heat ? degree(v.gpuTemp):percent(v.gpu),heat ? "GPU · temperatur":"Grafikkbelastning"){
                    chart(heat ? v.gpuHeat:v.gpuHistory,.orange,heat ? 110:100)
                }
            }
            HStack(spacing:9){
                card(1,"Minne","memorychip",.yellow,data.memory>0.8 ? "Høyt":"RAM",percent(data.memory*100),bytes(data.ram)+" / "+bytes(Int64(ProcessInfo.processInfo.physicalMemory))){chart(v.ramHistory,.yellow)}
                card(0,"Ledig","internaldrive",.blue,bytes(data.total),bytes(data.free),v.readRate.map{"Leser "+bytes($0)+"/s"} ?? "Måler …"){
                    GeometryReader{g in
                        Capsule().fill(.white.opacity(0.13))
                            .overlay(alignment:.leading){
                                Capsule().fill(Color(0x719ffe).gradient).frame(width:g.size.width*min(1,max(0,data.storage.fraction)))
                            }
                    }.frame(height:8).help("Andel av disken som er brukt")
                }
            }
            HStack(spacing:9){
                let peak=max(v.down.max() ?? 0,v.up.max() ?? 0)
                card(4,"Nettverk","wifi",.cyan,v.link,"↓ "+bytes(data.network.0)+"/s","↑ "+bytes(data.network.1)+"/s"){
                    ZStack{chart(v.down,.cyan,peak);chart(v.up,.mint,peak)}
                }
                let f=data.fan
                VStack(alignment:.leading,spacing:7){
                    HStack{
                        Prism(kind:5,symbol:"fanblades.fill",size:19);Text("Vifte").bold()
                        Spacer()
                        if f.rpm>=0 && f.limit>0 {Text("\(min(100,Int(f.rpm)*100/Int(f.limit))) %").font(.caption)}
                    }
                    Text(f.rpm>=0 ? "\(f.rpm) RPM":"–").font(.system(size:21,weight:.bold,design:.rounded))
                    FanButtons(compact:true)
                }.frame(maxWidth:.infinity).frame(height:select == nil ? 99:91).monitorCard(.mint)
            }
        }
    }
}
@MainActor final class Awake:ObservableObject {
    static let shared=Awake()
    @Published var system:Process?; @Published var screen:Process?
    @Published var error=""
    func toggle(_ display:Bool){
        let job=display ? screen:system
        if let job,job.isRunning {job.terminate();return}
        let p=Process()
        p.executableURL=URL(fileURLWithPath:"/usr/bin/caffeinate")
        p.arguments=[display ? "-d":"-i","-w",String(ProcessInfo.processInfo.processIdentifier)]
        p.terminationHandler={ [weak self] proc in Task{@MainActor in
            if self?.system === proc {self?.system=nil}
            if self?.screen === proc {self?.screen=nil}
        }}
        do{try p.run();error="";if display {screen=p}else{system=p}}catch{self.error=error.localizedDescription}
    }
}
struct QuickControls:View {
    let data:Reading
    @ObservedObject var awake=Awake.shared
    @AppStorage("movedTotal") var moved=0.0
    @AppStorage("removedApps") var removed=0
    @AppStorage("memoryActions") var memory=0
    func device(_ status:Bool?,_ symbol:String,_ name:String)->some View{
        Image(systemName:symbol).foregroundStyle(status==true ? Color.orange:.white.opacity(status==nil ? 0.3:0.8)).help(name+(status==nil ? " · ukjent":status==true ? " · i bruk":" · ledig"))
    }
    func stat(_ number:String,_ label:String)->some View{
        VStack{Text(number).font(.headline);Text(label).font(.caption).opacity(0.7)}.frame(maxWidth:.infinity)
    }
    var body:some View{
        VStack(spacing:12){
            HStack{
                device(data.monitor.camera,"video.fill","Standardkamera")
                device(data.monitor.mic,"mic.fill","Standardmikrofon")
                Spacer()
                Button{awake.toggle(false)}label:{Label("Hold våken",systemImage:"cup.and.saucer.fill")}.foregroundStyle(awake.system != nil ? Color.mint:.white).help("Hindre automatisk dvale til Klar avsluttes eller du slår det av")
                Button{awake.toggle(true)}label:{Label("Skjerm",systemImage:"display")}.foregroundStyle(awake.screen != nil ? Color.mint:.white).help("Hold skjermen på til Klar avsluttes eller du slår det av")
            }
            if !awake.error.isEmpty {Text(awake.error)}
            Divider()
            HStack{stat(bytes(Int64(moved)),"Til papirkurven");stat(String(removed),"Apper fjernet");stat(String(memory),"Minnetiltak")}
        }.monitorCard(.purple)
    }
}
