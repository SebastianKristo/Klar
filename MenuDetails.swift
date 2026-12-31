import SwiftUI
struct MacGlyph:View {
    var body:some View {
        VStack(spacing:0){
            RoundedRectangle(cornerRadius:3).fill(.linearGradient(colors:[Color(0xede4ff),Color(0x9a8efa)],startPoint:.top,endPoint:.bottom))
                .overlay{RoundedRectangle(cornerRadius:2).fill(.linearGradient(colors:[Color(0xa9f5fc),Color(0x756ce9)],startPoint:.topTrailing,endPoint:.bottomLeading)).padding(2)}
                .overlay(alignment:.top){Capsule().fill(Color(0xddd6ff)).frame(width:9,height:3)}
                .frame(width:36,height:25)
            Capsule().fill(.linearGradient(colors:[.white,Color(0x9490d3)],startPoint:.top,endPoint:.bottom)).frame(width:48,height:4)
        }.shadow(color:.cyan.opacity(0.28),radius:11).accessibilityHidden(true)
    }
}
struct ProcessorCards:View {
    let levels:[Int]
    let cores:Int
    @State var detail:Int?
    var body:some View {
        let hours=Int(ProcessInfo.processInfo.systemUptime/3600)
        let state=levels.last ?? ProcessInfo.processInfo.thermalState.rawValue
        HStack(spacing:9) {
            card(0,"clock.fill","Oppetid",hours>=24 ? String(hours/24)+" d":String(hours)+" t",hours>=168 ? "Macen har vært på i over en uke. Start på nytt hvis den føles treg.":"Tid siden Macen sist ble startet.",hours>=168)
            card(1,"thermometer.medium","Varme",["Normal","Lett","Høy","Kritisk"][min(3,state)],state>=2 ? "Reduser belastningen og sørg for god lufting.":"Macen har normal eller lett varmebelastning.",state>=2)
        }.padding(.horizontal,-7).padding(.vertical,9)
    }
    func card(_ id:Int,_ icon:String,_ title:String,_ value:String,_ body:String,_ warn:Bool)->some View {
        VStack(alignment:.leading,spacing:8){
            HStack{Image(systemName:icon).foregroundStyle(Color(0xdcd3fb));Text(title).fontWeight(.semibold);Spacer();Text(value).foregroundStyle(warn ? Color.yellow:.white)}
                .padding(12).background(.white.opacity(0.065),in:RoundedRectangle(cornerRadius:11))
            Text(body).font(.system(size:12)).foregroundStyle(.white.opacity(0.8)).fixedSize(horizontal:false,vertical:true).padding(.horizontal,12)
            Spacer(minLength:0)
            Button{detail=id;FX.play("tap")}label:{Label("Les mer",systemImage:"arrow.up.right").font(.callout.bold()).foregroundStyle(Color(0xb1d5ff))}.frame(maxWidth:.infinity,alignment:.trailing).padding([.trailing,.bottom],12)
                .popover(isPresented:Binding(get:{detail==id},set:{if !$0 {detail=nil}})){
                    VStack(alignment:.leading,spacing:10) {
                        Text(title).font(.headline)
                        if id==1 {ThermalHistory(levels:levels);Text("macOS rapporterer fire varmenivåer. Hver strek viser én måling mens menyen er åpen.")}
                        else {Text("Aktive prosessorkjerner  ·  "+String(cores));Text("Oppetid inkluderer hvilemodus. Lagre arbeidet før du starter på nytt.")}
                    }.frame(width:280).padding()
                }
        }.frame(maxWidth:.infinity).frame(height:136).background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:11))
            .overlay(RoundedRectangle(cornerRadius:11).stroke(.white.opacity(0.075)))
    }
}

struct GuardPanel:View {
    @ObservedObject var m:Model
    let version:String
    let close:()->Void
    let show:()->Void
    @State private var report:String?
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            HStack{Text("Beskyttelse").font(.system(size:17,weight:.semibold));Spacer();Button(action:close){Image(systemName:"xmark.circle.fill")}.help("Lukk")}
            Glass(a:.guarding).scaleEffect(0.53).frame(maxWidth:.infinity).frame(height:148)
                .overlay{if m.watchStatus.hasPrefix("Skanner"){ScanSweep().scaleEffect(0.52)}}
            Text(version).font(.headline).frame(maxWidth:.infinity)
            TimelineView(.periodic(from:.now,by:1)) { _ in
                status("ClamAV",ResidentAV.loadStatus,"shield")
            }
            status("Mappekontroll",m.watchStatus,"folder.badge.gearshape")
            status("Siste kontroll",m.lastCheck,"clock")
            status("Daglig skanning",report ?? "Ingen rapport fra bakgrunnsjobben ennå.","calendar")
            Spacer(minLength:0)
            Text("ClamAV kontrollerer filer. Mappekontroll blokkerer ikke åpning av filer.").font(.caption).opacity(0.72)
            HStack{
                SettingsLink{Label("Innstillinger",systemImage:"gearshape")}
                Spacer()
                Button("Åpne beskyttelse",action:show).buttonStyle(.bordered)
            }
        }.padding(20).task{report=await Task.detached{DailyReport.latest}.value}
    }
    func status(_ name:String,_ detail:String,_ symbol:String)->some View {
        VStack(alignment:.leading,spacing:6){
            Label(name,systemImage:symbol).fontWeight(.medium)
            Text(detail).font(.callout).foregroundStyle(.white.opacity(0.76)).lineLimit(4)
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.092),in:RoundedRectangle(cornerRadius:12))
    }
}
