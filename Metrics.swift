import SwiftUI
import Darwin

struct ProcessorSample {
    var user:UInt64,system:UInt64,idle:UInt64
    static func read()->Self? {
        var ticks=host_cpu_load_info_data_t()
        var count=mach_msg_type_number_t(MemoryLayout.size(ofValue:ticks)/MemoryLayout<integer_t>.size)
        let capacity=Int(count)
        let host=mach_host_self()
        defer {mach_port_deallocate(mach_task_self_,host)}
        let result=withUnsafeMutablePointer(to:&ticks) { ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:capacity) {
                host_statistics(host,HOST_CPU_LOAD_INFO,$0,&count)
            }
        }
        guard result==KERN_SUCCESS else{return nil}
        let v=ticks.cpu_ticks
        return Self(user:UInt64(v.0)+UInt64(v.3),system:UInt64(v.1),idle:UInt64(v.2))
    }
    func load(since p:Self)->Load? {
        var result=[0.0,0.0]
        guard klar_cpu([p.user,p.system,p.idle],[user,system,idle],&result) else{return nil}
        return Load(user:result[0],system:result[1])
    }
    static var chip:String {
        var n=0
        guard sysctlbyname("machdep.cpu.brand_string",nil,&n,nil,0)==0,n>0 else{return "CPU"}
        var buffer=[CChar](repeating:0,count:n)
        guard sysctlbyname("machdep.cpu.brand_string",&buffer,&n,nil,0)==0 else{return "CPU"}
        return String(cString:buffer)
    }
}
struct Load {
    var user:Double,system:Double
    var measured=Date()
    var busy:Double {user+system}
}
struct CPUPlot:View {
    let history:[Load]
    @State private var cursor:Int?
    var chosen:Int? {
        guard !history.isEmpty else{return nil}
        return min(history.count-1,max(0,(cursor ?? 39)+history.count-40))
    }
    func label(_ name:String,_ n:Double,_ color:Color)->some View {
        HStack(spacing:8){
            Capsule().fill(color).frame(width:4,height:36)
            VStack(alignment:.leading,spacing:2){
                Text(n.formatted(.number.precision(.fractionLength(1)))+" %").font(.system(size:15,weight:.medium)).monospacedDigit()
                Text(name).font(.caption).opacity(0.78)
            }
        }
    }
    var body:some View {
        HStack(spacing:17){
            GeometryReader { geo in
            Canvas{ctx,size in
                var grid=Path()
                for x in stride(from:0,to:size.width,by:10){grid.move(to:.init(x:x,y:0));grid.addLine(to:.init(x:x,y:size.height))}
                for y in stride(from:0,to:size.height,by:10){grid.move(to:.init(x:0,y:y));grid.addLine(to:.init(x:size.width,y:y))}
                ctx.stroke(grid,with:.color(.white.opacity(0.085)),lineWidth:0.55)
                for sys in [false,true] {
                    let color=sys ? Color(0xe27890):Color(0x8883ef)
                    var curve=Path()
                    var first:CGFloat=0
                    for (i,s) in history.enumerated(){
                        let x=size.width*CGFloat(40-history.count+i)/39
                        let y=size.height*(1-min(1,(sys ? s.system:s.busy)/100))
                        if i==0 {first=x;curve.move(to:.init(x:x,y:y))} else {curve.addLine(to:.init(x:x,y:y))}
                    }
                    guard !history.isEmpty else{continue}
                    ctx.stroke(curve,with:.color(color),lineWidth:1.2)
                    curve.addLine(to:.init(x:size.width,y:size.height));curve.addLine(to:.init(x:first,y:size.height));curve.closeSubpath()
                    ctx.fill(curve,with:.linearGradient(Gradient(colors:[color.opacity(0.42),color.opacity(0.08)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                    if let chosen {
                        let x=size.width*CGFloat(40-history.count+chosen)/39
                        let load=history[chosen]
                        let y=size.height*(1-min(1,(sys ? load.system:load.busy)/100))
                        if cursor != nil && !sys {
                            var guide=Path();guide.move(to:CGPoint(x:x,y:0));guide.addLine(to:CGPoint(x:x,y:size.height))
                            ctx.stroke(guide,with:.color(.white.opacity(0.52)),style:StrokeStyle(lineWidth:1,dash:[3,3]))
                        }
                        ctx.fill(Path(ellipseIn:CGRect(x:x-2.5,y:y-2.5,width:5,height:5)),with:.color(color))
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover{phase in
                switch phase {
                case .active(let point):cursor=Int((point.x/max(1,geo.size.width)*39).rounded())
                case .ended:cursor=nil
                }
            }.overlay(alignment:.topLeading){
                if cursor != nil,let chosen {
                    Text(history[chosen].measured.formatted(date:.omitted,time:.standard))
                        .font(.caption.monospacedDigit()).padding(5).background(.black.opacity(0.56),in:Capsule()).allowsHitTesting(false)
                }
            }
            }
            if let chosen {
                let load=history[chosen]
                VStack(alignment:.leading,spacing:12){
                    label("Ledig",max(0,100-load.busy),.gray.opacity(0.5))
                    label("Bruker",load.user,Color(0x8883ef))
                    label("System",load.system,Color(0xe27890))
                }.frame(width:104)
            } else {Text("Måler …").font(.callout)}
        }.frame(height:139).padding(.vertical,8)
    }
}
struct MemoryPlot:View {
    let data:Reading
    func parts(_ total:Int64)->[Int64]{
        var values=[Int64](repeating:0,count:4)
        _=klar_ram_parts(total,data.active,data.wired,data.compressed,&values)
        return values
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            let total=Int64(ProcessInfo.processInfo.physicalMemory)
            let sizes=parts(total)
            let colors:[Color]=[Color(0x9895ff),Color(0xff9f9a),.cyan,.white.opacity(0.22)]
            GeometryReader{g in
                HStack(spacing:0){
                    ForEach(0..<4){i in
                        colors[i].frame(width:g.size.width*Double(sizes[i])/Double(max(total,data.ram)))
                    }
                }.clipShape(Capsule())
            }.frame(height:12)
            ForEach(0..<4){i in
                HStack {
                    Circle().fill(colors[i]).frame(width:9,height:9)
                    Text(["Aktivt","Låst","Komprimert","Øvrig minne"][i]);Spacer();Text(bytes(sizes[i])).monospacedDigit()
                }
            }
            HStack {Text("Vekslefil i bruk");Spacer();Text(data.swap.map(bytes) ?? "–")}.opacity(0.74)
        }
    }
}
