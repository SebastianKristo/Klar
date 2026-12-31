import SwiftUI

struct Wiper:View,Animatable {
    var phase:Double
    var animatableData:Double {get{phase} set{phase=newValue}}
    var body:some View {
        Canvas {c,_ in
            let dx=1-2*phase
            let p=CGPoint(x:168,y:2)
            let end=CGPoint(x:168+119*dx,y:59+41*(1-dx*dx))
            func blade(_ x:Double,_ y:Double)->CGPoint {
                CGPoint(x:end.x+x+dx*y*0.34,y:end.y+y)
            }
            func stroke(_ a:CGPoint,_ b:CGPoint,_ width:CGFloat,_ color:Color){
                var line=Path()
                line.move(to:a);line.addLine(to:b)
                c.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round))
            }
            let sparkle=max(0,1-abs(dx))
            for i in 0..<85 {
                let t=Double(i)*2.39996
                let r=Double(i%19)*3
                let x=end.x+sin(t)*r,y=end.y+cos(t)*r
                let s=Double(i%5+1)*0.49
                c.fill(Path(ellipseIn:CGRect(x:x,y:y,width:s,height:s)),with:.color(.white.opacity(sparkle*0.62)))
            }
            stroke(CGPoint(x:169,y:11),blade(0,10),13,Color(0x831474).opacity(0.36))
            stroke(blade(0,-38),blade(0,69),18,Color(0x771766).opacity(0.27))
            stroke(blade(0,-41),blade(0,63),17,Color(0xc4b3e9))
            stroke(blade(-1,-43),blade(-1,58),14,Color(0xf2ebff))
            stroke(blade(-3,1),blade(-3,42),3,Color(0x73618c))
            stroke(CGPoint(x:168,y:6),blade(0,4),13,Color(0x9785c4))
            stroke(p,end,12,Color(0xf7f2ff))
            stroke(p,end,5,.white)
            for joint in [p,end] {
                let rect=CGRect(x:joint.x-8,y:joint.y-5,width:16,height:11)
                c.fill(Path(ellipseIn:rect.offsetBy(dx:0,dy:4)),with:.color(Color(0x876aa3)))
                c.fill(Path(ellipseIn:rect),with:.linearGradient(Gradient(colors:[.white,Color(0xc1b5eb)]),startPoint:CGPoint(x:joint.x,y:joint.y-4),endPoint:CGPoint(x:joint.x,y:joint.y+5)))
            }
        }.frame(width:335,height:171).allowsHitTesting(false)
    }
}

struct AppMark:View {
    var body:some View {
        ZStack{
            Capsule().fill(.white).frame(width:22,height:95).rotationEffect(.degrees(36)).offset(x:-8,y:-35)
            Capsule().fill(.white).frame(width:22,height:53).rotationEffect(.degrees(-39)).offset(x:-28,y:-52)
            Capsule().fill(.white).frame(width:21,height:50).rotationEffect(.degrees(-40)).offset(x:28,y:-18)
            ForEach(0..<16){i in
                let d=CGFloat(18-i%5*2)
                Circle().fill(.white.opacity(0.91)).frame(width:d,height:d)
                    .offset(x:CGFloat((i*47)%113)-52,y:CGFloat((i*31)%63)+14)
            }
        }.shadow(color:.blue.opacity(0.65),radius:3,y:7)
    }
}
struct Pearl:View {
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var rising=false
    var body:some View {
        ZStack {
            Circle().fill(RadialGradient(colors:[Color(0xffdef7),Color(0xf69ae5),Color(0xae20bb),Color(0x6a0b82)],center:UnitPoint(x:0.68,y:0.19),startRadius:1,endRadius:44))
                .overlay(Circle().stroke(.white.opacity(0.35),lineWidth:0.7))
            Circle().fill(.white.gradient).frame(width:14).offset(x:-11,y:6)
            Circle().fill(.white.gradient).frame(width:8).offset(x:-20,y:-1)
            Ellipse().fill(.white.opacity(0.65)).frame(width:10,height:4).rotationEffect(.degrees(30)).offset(x:10,y:-14)
        }.frame(width:44,height:44).shadow(color:.pink.opacity(0.35),radius:8,y:6)
        .rotationEffect(.degrees(rising ? -12:9)).offset(y:rising ? -10:5)
        .onAppear{if !reduce {withAnimation(.easeInOut(duration:1.3).repeatForever()){rising=true}}}
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct Flight:ViewModifier,Animatable {
    var x:CGFloat,y:CGFloat,phase:CGFloat
    var animatableData:AnimatablePair<AnimatablePair<CGFloat,CGFloat>,CGFloat> {
        get{.init(.init(x,y),phase)}
        set{x=newValue.first.first;y=newValue.first.second;phase=newValue.second}
    }
    func body(content:Content)->some View {
        let lift=abs(sin(CGFloat.pi*phase))
        content.scaleEffect(x:1+0.09*lift,y:1-0.045*lift)
            .rotationEffect(.degrees(24*sin(Double.pi*Double(phase))))
            .shadow(color:.pink.opacity(0.32*lift),radius:12,y:12+lift*14)
            .position(x:x,y:y-66*lift)
    }
}
struct StorageBubbles:View {
    let list:[Entry]
    var selected=Set<URL>()
    let select:(Entry)->Void
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var page=0
    var index:Int {min(page,max(0,(list.count-1)/8))}
    var body:some View {
        VStack{
            BubbleField(entries:Array(list.dropFirst(index*8).prefix(8)),selected:selected,select:select)
                .id(index).transition(reduce ? .opacity:.opacity.combined(with:.scale(scale:0.74)))
            if list.count>8 {
                HStack {
                    Button{page=max(0,index-1)}label:{Image(systemName:"chevron.left")}.disabled(index==0)
                    Text("Side "+String(index+1)+" av "+String((list.count+7)/8)).monospacedDigit()
                    Button{page=index+1}label:{Image(systemName:"chevron.right")}.disabled((index+1)*8>=list.count)
                }
            }
        }.onChange(of:list.first?.id){page=0}.animation(reduce ? nil:.spring(duration:0.4),value:index)
    }
}
struct BubbleField:View {
    let entries:[Entry]
    var selected=Set<URL>()
    let select:(Entry)->Void
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var hover:String?
    @State var loaded=false
    func layout()->[KlarDisc] {
        var discs=Array(repeating:KlarDisc(),count:entries.count)
        let focus=reduce ? -1:(entries.firstIndex{$0.id==hover} ?? -1)
        _=klar_discs(entries.map(\.size),entries.count,Int32(focus),&discs)
        return discs
    }
    var body:some View {
        GeometryReader{g in
            let edge=min(g.size.width,g.size.height)
            let discs=layout()
            ZStack{
                ForEach(Array(entries.enumerated()),id:\.element.id){i,e in
                    let d=discs[i].r*2*edge
                    Button{FX.play("tap");select(e)}label:{
                        VStack(spacing:5){
                            Image(nsImage:NSWorkspace.shared.icon(forFile:e.url.path)).resizable().frame(width:d*0.3,height:d*0.3).shadow(radius:5,y:4)
                            Text(e.name).font(.system(size:12,weight:.medium)).lineLimit(1).truncationMode(.middle)
                            if d>85 {Text(bytes(e.size)).font(.caption.bold()).opacity(0.8)}
                        }.padding(9).frame(width:d,height:d).background{
                            let glow=selected.contains(e.url) ? Color(0xfb46d3):Color(0x9249fc)
                            Circle().fill(RadialGradient(colors:[glow.opacity(0.86),glow.opacity(0.27),Color(0x14082f).opacity(0.68),glow.opacity(0.4)],center:.bottom,startRadius:0,endRadius:d))
                                .overlay(Circle().stroke(hover==e.id ? .pink:glow.opacity(0.92),lineWidth:hover==e.id ? 5:1))
                                .shadow(color:glow.opacity(0.25),radius:10)
                        }.contentShape(Circle())
                    }.buttonStyle(.plain).help(e.url.path).onHover{inside in if inside {hover=e.id} else if hover==e.id {hover=nil}}
                    .scaleEffect(reduce ? 1: !loaded && !CommandLine.arguments[0].hasSuffix("/check") ? 0.3:1)
                    .animation(reduce ? nil:.spring(duration:0.48,bounce:0.25).delay(Double(i)*0.055),value:loaded)
                    .position(x:g.size.width*0.5+(discs[i].x-0.5)*edge,y:g.size.height*0.5+(discs[i].y-0.5)*edge)
                    .animation(reduce ? nil:.spring(duration:0.36,bounce:0.19),value:hover)
                    .zIndex(hover==e.id ? 9:Double(i+1))
                }
            }.frame(width:g.size.width,height:g.size.height).onAppear{loaded=true}
        }
    }
}
struct CompletionCard:View {
    @ObservedObject var m:Model
    let receipt:String
    @State var entered=false
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        GeometryReader{g in
            let w=g.size.width*0.81
            let h=g.size.height*0.83
            ZStack(alignment:.bottom){
                RoundedRectangle(cornerRadius:27).fill(.linearGradient(colors:[.white.opacity(0.42),.white.opacity(0.12)],startPoint:.topLeading,endPoint:.bottomTrailing))
                HStack(spacing:0){
                    Glass(a:m.area == .smart ? .clean:m.area).scaleEffect(w/780).frame(width:w*0.44).offset(x:-w*0.08)
                    VStack(alignment:.leading,spacing:22){
                        Text(m.area == .apps ? "Programmer":"Resultat").font(.system(size:36,weight:.semibold))
                        HStack(spacing:14){
                            Image(systemName:m.area == .apps ? "arrow.up.circle.fill":"checkmark.circle.fill").font(.system(size:39)).foregroundStyle(m.area.tint.gradient)
                            Text(receipt).font(.system(size:19,weight:.medium)).lineLimit(7).minimumScaleFactor(0.7)
                        }
                    }.padding(.trailing,20)
                    Spacer()
                }.frame(height:h)
                HStack{
                    Button("Vis logg"){m.reset(.history)}.buttonStyle(.plain)
                    Spacer()
                    Button("Administrer flere"){if m.area == .apps {m.reset(.tools)} else {m.scan()}}.buttonStyle(FrostButton())
                    Button("Ferdig"){m.reset(m.area)}.buttonStyle(FrostButton(primary:true))
                }.padding(22)
            }.frame(width:w,height:h)
            .scaleEffect(entered || reduced || CommandLine.arguments[0].hasSuffix("/check") ? 1:0.87)
            .onAppear{withAnimation(reduced ? nil:.spring(duration:0.52,bounce:0.13)){entered=true}}
            .position(x:g.size.width/2,y:(g.size.height-51)/2)
        }
    }
}
struct LiquidLight:View {
    let tint:Color
    let position:CGFloat
    var body:some View {
        ZStack {
            Ellipse().fill(.radialGradient(colors:[tint.opacity(0.42),.clear],center:.center,startRadius:0,endRadius:175))
                .frame(width:360,height:330).offset(x:position*26,y:14)
            ForEach(0..<16,id:\.self){i in
                let angle=CGFloat(i)*2.4
                let r=CGFloat(145+i%5*8)
                let d=CGFloat(2+i%3)
                Circle().fill(.white.opacity(0.34)).frame(width:d,height:d)
                    .offset(x:cos(angle)*r,y:sin(angle)*r*0.8)
            }.rotationEffect(.degrees(Double(position)*13))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct Shine:View {
    let phase:CGFloat
    var body:some View {
        LinearGradient(colors:[.clear,.white.opacity(0.05),.white.opacity(0.26),.white.opacity(0.03),.clear],startPoint:.leading,endPoint:.trailing)
            .frame(width:102,height:420).rotationEffect(.degrees(24)).offset(x:phase*223)
            .blendMode(.screen).allowsHitTesting(false).accessibilityHidden(true)
    }
}
struct SpringButton:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) var reduce
    func makeBody(configuration:Configuration)->some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduce ? 0.92:1)
            .brightness(configuration.isPressed ? 0.10:0)
            .animation(reduce ? nil:.spring(duration:0.29,bounce:0.34),value:configuration.isPressed)
    }
}
