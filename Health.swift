import SwiftUI

extension KlarSeries {
    static func summarize(_ values:[Double],range:Int=40)->Self {
        var result=Self()
        let samples=Array(values.suffix(40))
        klar_series(samples,samples.count,range,&result)
        return result
    }
}

enum HealthAdvice:Int32 {
    case normal,disk,ram,cpu,battery,heat
    var title:String {["Normal","Lite plass","Høy minnebruk","Høy CPU-bruk","Lite batteri","Høy varme"][Int(rawValue)]}
    var headline:String {["Sjekk Macen med Smart pleie","Se hva som tar plass","Se hvilke apper som bruker minne","Sjekk prosessorbelastningen","Koble til strøm","Gi Macen en pause"][Int(rawValue)]}
    var explanation:String {[
        "Undersøk hurtigbuffer, installasjonsfiler og duplikater.",
        "Mindre enn 10 % av disken er ledig. Finn de største mappene i Plasslinse.",
        "Minst 90 % av minnet er i bruk. Se hvilke apper som bruker mest.",
        "CPU-bruken har vært minst 85 % i snitt over fem målinger.",
        "Du har 15 % batteri eller mindre igjen. Lagre arbeidet ditt.",
        "macOS melder om høy varme. Se hvilke apper som bruker mest CPU."
    ][Int(rawValue)]}
    var action:String {["Kjør Smart pleie","Åpne Plasslinse","Åpne Minne","Åpne CPU","Åpne Batteri","Åpne CPU"][Int(rawValue)]}
    static func read(_ data:Reading,_ history:[Load],_ thermal:Int)->Self{
        let summary=KlarSeries.summarize(history.map(\.busy))
        let percent=Int32(data.charge.filter(\.isNumber)) ?? -1
        return Self(rawValue:klar_advice(data.free,data.total,data.memory,summary.recent,summary.consecutive,data.externalPower ? -1:percent,Int32(thermal))) ?? .normal
    }
}
struct HealthPanel:View {
    let data:Reading,advice:HealthAdvice
    let cpu:[Load],memory:[Double]
    let select:(Int)->Void
    @State private var range=40
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        VStack(alignment:.leading,spacing:15){
            HStack{
                Text("Mac-status").font(.system(size:17,weight:.semibold))
                Spacer()
                Button{select(7)}label:{Image(systemName:"xmark.circle.fill")}.help("Lukk")
            }
            HStack(spacing:22){
                MacGlyph().scaleEffect(1.7).frame(width:96,height:80)
                VStack(alignment:.leading,spacing:5){
                    Text(advice.title).font(.title2.weight(.medium)).foregroundStyle(advice == .normal ? Color.mint:.yellow)
                    Text(advice.explanation).font(.callout).opacity(0.8).fixedSize(horizontal:false,vertical:true)
                }
            }.frame(height:104)
            HStack {
                Text("Siste målinger").fontWeight(.medium)
                Spacer()
                Picker("Siste målinger",selection:$range){
                    ForEach([5,20,40],id:\.self){Text(String($0)).tag($0)}
                }.labelsHidden().pickerStyle(.segmented).frame(width:162)
            }
            chart("CPU",3,cpu.map(\.busy),Color(0xb3a4ff))
            chart("Minne",1,memory,Color(0x64edd8))
            Button{select(0)}label:{
                VStack(alignment:.leading,spacing:12){
                    HStack{Label("Lagring",systemImage:"internaldrive.fill");Spacer();Text(bytes(data.free)+" ledig");Image(systemName:"chevron.right")}
                    GeometryReader{geo in
                        let fraction=data.storage.fraction
                        Capsule().fill(.white.opacity(0.15)).overlay(alignment:.leading){
                            Capsule().fill(.linearGradient(colors:[Color(0xc89afc),Color(0xffb1a2)],startPoint:.leading,endPoint:.trailing)).frame(width:geo.size.width*fraction)
                        }
                    }.frame(height:7)
                }.padding(15).background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:13))
            }
            Text("Trykk på en graf for å se detaljer.").font(.callout).opacity(0.7)
            Spacer(minLength:0)
        }.padding(19)
    }
    func chart(_ title:String,_ index:Int,_ samples:[Double],_ color:Color)->some View {
        let summary=KlarSeries.summarize(samples,range:range)
        let visible=Array(samples.suffix(range))
        return Button{select(index)}label:{
            VStack(spacing:10){
                HStack{Label(title,systemImage:index==3 ? "cpu":"memorychip");Spacer()
                    Text(samples.last.map{String(format:"%.1f %%",$0)} ?? "Måler …").monospacedDigit().contentTransition(.numericText())
                    Image(systemName:"chevron.right").opacity(0.7)}
                Canvas{c,s in
                    var grid=Path()
                    for i in 0...4 {
                        let y=s.height*CGFloat(i)/4
                        grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:s.width,y:y))
                    }
                    c.stroke(grid,with:.color(.white.opacity(0.1)),lineWidth:0.6)
                    guard !visible.isEmpty else{return}
                    var p=Path()
                    let left=s.width*Double(range-visible.count)/Double(range-1)
                    for (i,value) in visible.enumerated(){
                        let point=CGPoint(x:left+s.width*Double(i)/Double(range-1),y:s.height*(1-min(1,value/100)))
                        if i==0 {p.move(to:point)} else {p.addLine(to:point)}
                        if i==visible.count-1 {c.fill(Path(ellipseIn:CGRect(x:point.x-3,y:point.y-3,width:6,height:6)),with:.color(color))}
                    }
                    c.stroke(p,with:.color(color),lineWidth:1.5)
                    p.addLine(to:CGPoint(x:s.width,y:s.height));p.addLine(to:CGPoint(x:left,y:s.height))
                    c.fill(p,with:.linearGradient(Gradient(colors:[color.opacity(0.42),.clear]),startPoint:.zero,endPoint:CGPoint(x:0,y:s.height)))
                }.frame(height:53).id(range).transition(.opacity).animation(reduced ? nil:.easeOut(duration:0.22),value:range)
                HStack{
                    Text(summary.valid==0 ? "Venter på målinger":String(format:"Snitt %.1f %%",summary.mean))
                    Spacer()
                    if summary.valid>0 {Text(String(format:"Topp %.1f %%",summary.peak))}
                }.font(.caption.monospacedDigit()).opacity(0.8).contentTransition(.numericText())
            }.padding(15).background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:13))
        }
    }
}
