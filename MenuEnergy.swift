import SwiftUI
import IOKit

struct BatteryHealth {
    var adapter:Int?,connected:Bool?
    var cycles:Int?, capacity:Int?, temperature:Double?,watts:Double?
    private static let reportedCapacity:Int? = {
        let r=LocalResult.run("/usr/sbin/system_profiler",["SPPowerDataType","-json"])
        guard r.status==0,let obj=try? JSONSerialization.jsonObject(with:Data(r.output.utf8)) else{return nil}
        func search(_ x:Any)->Int? {
            if let d=x as? [String:Any] {
                if let value=d["sppower_battery_health_maximum_capacity"] as? String {return Int(value.filter(\.isNumber))}
                for v in d.values {if let n=search(v){return n}}
            }
            if let list=x as? [Any] {for v in list {if let n=search(v){return n}}}
            return nil
        }
        return search(obj)
    }()
    static func read()->Self {
        let service=IOServiceGetMatchingService(kIOMainPortDefault,IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else{return Self()}
        defer{IOObjectRelease(service)}
        let details=IORegistryEntryCreateCFProperty(service,"BatteryData" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any]
        func number(_ key:String)->Int? {
            IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? Int ?? details?[key] as? Int
        }
        var state=Self()
        state.connected=IORegistryEntryCreateCFProperty(service,"ExternalConnected" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? Bool
        if let adapter=IORegistryEntryCreateCFProperty(service,"AdapterDetails" as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? [String:Any],let watts=adapter["Watts"] as? Int,watts>0 && watts<=500 {
            state.adapter=watts
        }
        func current(_ key:String)->Int32? {
            (IORegistryEntryCreateCFProperty(service,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue() as? NSNumber)?.int32Value
        }
        if let voltage=number("Voltage"),let amps=current("InstantAmperage") ?? current("Amperage"){
            let measured=klar_battery_watts(Int32(clamping:voltage),amps)
            if measured.isFinite {state.watts=measured}
        }
        if let n=number("CycleCount"),n>=0 {state.cycles=n}
        if let n=number("Temperature"),(1..<9000).contains(n){state.temperature=Double(n)/100}
        if let design=number("DesignCapacity"),let full=number("AppleRawMaxCapacity"),design>0,full>0,full<1000000 {
            state.capacity=Int((100*Double(full)/Double(design)).rounded())
        }
        state.capacity=reportedCapacity ?? state.capacity
        return state
    }
}
struct BatteryPanel:View {
    let data:Reading
    @Environment(\.accessibilityReduceMotion) var reduced
    @State var facts:BatteryHealth?
    var level:Int? {Int(data.charge.filter(\.isNumber))}
    func tile(_ text:String,_ symbol:String,_ value:String)->some View{
        VStack(alignment:.leading,spacing:12){
            Label(text,systemImage:symbol).fontWeight(.medium).opacity(0.8)
            Text(value).font(.system(size:21,weight:.medium)).monospacedDigit().contentTransition(.numericText())
        }.padding(15).frame(maxWidth:.infinity,alignment:.leading).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:12))
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16){
            HStack(spacing:28){
                ZStack{
                    Circle().stroke(.white.opacity(0.09),lineWidth:12)
                    Circle().trim(from:0,to:CGFloat(min(100,level ?? 0))/100)
                        .stroke(AngularGradient(colors:[.cyan,.mint,Color(0x98fdbd)],center:.center),style:StrokeStyle(lineWidth:12,lineCap:.round))
                        .rotationEffect(.degrees(-90)).shadow(color:.mint.opacity(0.48),radius:7)
                    Text(data.charge).font(.system(size:26,weight:.semibold)).monospacedDigit().contentTransition(.numericText())
                }.frame(width:126,height:126)
                VStack(alignment:.leading,spacing:9){
                    Image(systemName:"bolt.fill").font(.title2).foregroundStyle(.mint)
                    if data.externalPower,let w=data.battery.adapter {Text("Lader · \(w) W").font(.headline)}
                    Text(data.flow).font(.headline)
                    Text(data.power).font(.callout).opacity(0.8)
                    Text(ProcessInfo.processInfo.isLowPowerModeEnabled ? "Sparebluss på":"Sparebluss av").opacity(0.72)
                }
            }.padding(.horizontal,12).frame(height:168)
            if level != nil {
                Text("Batterihelse").font(.system(size:16,weight:.medium))
                HStack(spacing:10){
                    tile("Kapasitet","battery.100percent",facts?.capacity.map{"\($0) %"} ?? "–")
                    tile("Ladesykluser","arrow.triangle.2.circlepath",facts?.cycles.map{String($0)} ?? "–")
                }
                if let temp=facts?.temperature {
                    tile("Batteritemperatur","thermometer.medium",String(format:"%.1f °C",temp))
                } else {
                    tile("Strømkilde","powerplug.fill",data.externalPower ? "Strømadapter":"Batteri")
                }
                Text("W ved lynet er laderens oppgitte effekt. Lading og tapping viser netto effekt ved batteriet. Kapasiteten er et anslag basert på full ladekapasitet og opprinnelig kapasitet. En strek betyr at målingen mangler.").opacity(0.68).fixedSize(horizontal:false,vertical:true)
            }
            Button("Åpne batteriinnstillinger ↗"){openLink("x-apple.systempreferences:com.apple.Battery-Settings.extension")}.foregroundStyle(Color(0xacdfff))
        }.task{
            guard level != nil else{return}
            repeat {
                let next=await Task.detached{BatteryHealth.read()}.value
                withAnimation(reduced ? nil:.easeOut(duration:0.25)){facts=next}
                try? await Task.sleep(for:.seconds(30))
            } while !Task.isCancelled
        }.id(level != nil)
    }
}
struct TrafficCard:View {
    let meter:KlarMeter
    let incoming:Bool
    let ready:Bool
    var body:some View {
        let tint=Color(incoming ? 0xadaaff:0xff99bd)
        VStack(alignment:.leading,spacing:6) {
            Label(incoming ? "Nedlasting":"Opplasting",systemImage:incoming ? "arrow.down.circle.fill":"arrow.up.circle.fill").foregroundStyle(tint)
            Text(ready ? bytes(meter.rate)+"/s":"—").font(.system(size:20,weight:.semibold))
            Text("Topp "+bytes(meter.peak)+"/s").font(.caption).opacity(0.78)
        }.lineLimit(1).minimumScaleFactor(0.7).monospacedDigit().contentTransition(.numericText())
        .padding(12).frame(maxWidth:.infinity,alignment:.leading)
        .background(LinearGradient(colors:[tint.opacity(0.23),tint.opacity(0.06)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:14))
        .overlay{RoundedRectangle(cornerRadius:14).stroke(tint.opacity(0.24),lineWidth:0.8)}
    }
}
struct NetworkPlot:View {
    let history:[(Double,Double)]
    @State private var cursor:CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var revealed=false
    var body:some View {
        let peak=max(1,history.map{max($0.0,$0.1)}.max() ?? 0)
        GeometryReader { proxy in
            let width=max(1,proxy.size.width)
            let slot=Int(((cursor ?? width)*39/width).rounded())
            let index=slot-40+history.count
            Canvas{c,s in
                var grid=Path()
                for x in stride(from:0,to:s.width,by:12){grid.move(to:CGPoint(x:x,y:0));grid.addLine(to:CGPoint(x:x,y:s.height))}
                for y in stride(from:0,to:s.height,by:12){grid.move(to:CGPoint(x:0,y:y));grid.addLine(to:CGPoint(x:s.width,y:y))}
                c.stroke(grid,with:.color(.white.opacity(0.1)),lineWidth:0.6)
                guard !history.isEmpty else{return}
                for i in 0...1 {
                    let tint=Color(i==0 ? 0xadaaff:0xff99bd)
                    var p=Path()
                    for (j,v) in history.enumerated(){
                        let point=CGPoint(x:(s.width-8)*Double(40-history.count+j)/39+4,y:s.height-5-(s.height-10)*(i==0 ? v.0:v.1)/peak)
                        if j==0 {p.move(to:point)} else {p.addLine(to:point)}
                        if j==index {
                            c.fill(Path(ellipseIn:CGRect(x:point.x-7,y:point.y-7,width:14,height:14)),with:.color(tint.opacity(0.24)))
                            c.fill(Path(ellipseIn:CGRect(x:point.x-3,y:point.y-3,width:6,height:6)),with:.color(tint))
                        }
                    }
                    c.stroke(p,with:.color(tint),lineWidth:1.8)
                    p.addLine(to:CGPoint(x:s.width-4,y:s.height))
                    p.addLine(to:CGPoint(x:4+(s.width-8)*Double(40-history.count)/39,y:s.height))
                    c.fill(p,with:.linearGradient(Gradient(colors:[tint.opacity(0.38),tint.opacity(0.03)]),startPoint:.zero,endPoint:CGPoint(x:0,y:s.height)))
                }
            }.contentShape(Rectangle()).onContinuousHover { phase in
                if case let .active(point)=phase {cursor=point.x} else {cursor=nil}
            }.overlay(alignment:.topLeading){
                if cursor != nil, history.indices.contains(index) {
                    let sample=history[index]
                    Text("↓ "+bytes(Int64(clamping:UInt64(sample.0)))+"/s    ↑ "+bytes(Int64(clamping:UInt64(sample.1)))+"/s")
                        .font(.caption.monospacedDigit()).padding(6).background(.black.opacity(0.75),in:Capsule()).allowsHitTesting(false)
                }
            }.overlay{if history.count<2 {Text("Samler målinger …").opacity(0.7)}}
        }.frame(height:105)
        .mask(alignment:.trailing) {
            Rectangle().scaleEffect(x:revealed || reduced ? 1:0,y:1,anchor:.trailing)
        }.onAppear {
            withAnimation(reduced ? nil:.easeOut(duration:0.46)){revealed=true}
        }
    }
}
