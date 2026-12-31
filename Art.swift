import SwiftUI
extension Color {
    init(_ hex:Int){self.init(red:Double(hex>>16)/255,green:Double(hex>>8&255)/255,blue:Double(hex&255)/255)}
}
extension Area {
    var tint:Color {Color([0xc13edc,0x81d35b,0xf764b7,0xf88e39,0x5187fe,0x50d7cb,0x9276ff,0x50c3ff,0xbb8bff,0x998bff][id])}
    var deep:Color {Color([0x150844,0x052313,0x310b31,0x371225,0x04104c,0x073437,0x140748,0x05234e,0x11083e,0x11083e][id])}
    var glyph:String {["desktopcomputer","circle.inset.filled","hand.raised.fill","bolt.fill","hammer.fill","folder.fill","magnifyingglass","icloud.fill","square.3.layers.3d","waveform.path.ecg.rectangle.fill"][id]}
    var features:[String] {[
        ["Hurtigskanning","Systemopprydding","Signaturkontroll"],
        ["Hurtigbuffer og logger","E-postvedlegg","Nettleserbuffer"],
        ["Kodesignaturer","Tilgangsforespørsler","ClamAV"],
        ["Minne og CPU","Bakgrunnstjenester","Påloggingsobjekter"],
        ["Avinstallering","Tilknyttede filer","Installasjonsfiler"],
        ["Duplikater","Lignende bilder","Store og gamle filer"],
        ["Største mapper","Lagringskart","Eksterne disker"],
        ["iCloud Drive","Lokale skymapper","Frigjør lokal plass"],[],[]][id]}
}
struct Sky:View {
    var area:Area
    var body:some View {
        ZStack {
            area.deep
            RadialGradient(colors:[area.tint.opacity(0.61),.clear],center:UnitPoint(x:0.27,y:0.14),startRadius:10,endRadius:620)
            RadialGradient(colors:[(area == .smart ? Color(0x8144c7):area.tint).opacity(0.64),.clear],center:UnitPoint(x:0.24,y:0.97),startRadius:10,endRadius:480)
            LinearGradient(colors:[.clear,area.tint.opacity(0.09)],startPoint:.center,endPoint:.bottomTrailing)
        }
    }
}
struct Medal:View {
    let a:Area
    var body:some View {
        Group {
            if a == .smart {DisplayArt().scaleEffect(0.065).frame(width:24,height:24)}
            else {Prism(kind:a.id,symbol:a.glyph)}
        }.foregroundStyle(LinearGradient(colors:[.white,Color(0xa489ce)],startPoint:.top,endPoint:.bottom))
        .frame(width:25,height:25).shadow(color:.black.opacity(0.45),radius:2,y:3)
    }
}
struct PanelShape:Shape {
    func path(in r:CGRect)->Path {
        var p=Path()
        p.move(to:.init(x:60,y:2))
        p.addQuadCurve(to:.init(x:275,y:2),control:.init(x:170,y:-3))
        p.addQuadCurve(to:.init(x:306,y:24),control:.init(x:300,y:3))
        p.addLine(to:.init(x:334,y:146))
        p.addQuadCurve(to:.init(x:310,y:171),control:.init(x:340,y:171))
        p.addLine(to:.init(x:25,y:171))
        p.addQuadCurve(to:.init(x:1,y:146),control:.init(x:-4,y:171))
        p.addLine(to:.init(x:31,y:24))
        p.addQuadCurve(to:.init(x:60,y:2),control:.init(x:35,y:4))
        return p
    }
}
struct DisplayArt:View {
    var phase:Double=0
    var body:some View {
        ZStack(alignment:.top){
            Ellipse().fill(.black.opacity(0.45)).frame(width:265,height:9).blur(radius:6).offset(y:236)
            Rectangle().fill(LinearGradient(colors:[Color(0x9283ae),Color(0xe3deff),.white],startPoint:.top,endPoint:.bottom)).frame(width:119,height:75).offset(y:162)
            Image(systemName:"circle.dotted").font(.system(size:26,weight:.heavy)).foregroundStyle(Color(0x9981bd)).rotationEffect(.degrees(phase*180)).offset(y:190)
            Capsule().fill(LinearGradient(colors:[Color(0x725e9b),.white,Color(0xd3cdec),.white,Color(0x59487f)],startPoint:.leading,endPoint:.trailing)).frame(width:142,height:10).offset(y:234)
            PanelShape().fill(LinearGradient(colors:[Color(0x993783),Color(0xffa1f6),Color(0x85246a)],startPoint:.leading,endPoint:.trailing)).offset(y:8)
            PanelShape().fill(LinearGradient(colors:[Color(0xffd7ee),Color(0xeb77cb),Color(0xba348f),Color(0x7b156e)],startPoint:.top,endPoint:.bottom))
                .overlay(RadialGradient(colors:[.white.opacity(0.65),.clear],center:.top,startRadius:1,endRadius:120))
                .overlay(Ellipse().stroke(.white.opacity(0.12),lineWidth:52).frame(width:550,height:180).offset(y:-53))
                .clipShape(PanelShape()).overlay(PanelShape().stroke(.white.opacity(0.26),lineWidth:1)).frame(height:171)
            ScreenPolish(phase:phase).frame(width:335,height:171)
            Wiper(phase:phase)
        }.frame(width:335,height:246)
    }
}
struct Gem:Shape {
    let a:Area
    func path(in r:CGRect)->Path {
        if a == .clean {return Path(ellipseIn:r)}
        if a == .lens || a == .cloud {return Path(roundedRect:r,cornerRadius:79,style:.continuous)}
        if a == .speed {
            var p=Path()
            p.move(to:CGPoint(x:36,y:6));p.addLine(to:CGPoint(x:234,y:6))
            p.addQuadCurve(to:CGPoint(x:259,y:31),control:CGPoint(x:259,y:6))
            p.addLine(to:CGPoint(x:259,y:219))
            p.addQuadCurve(to:CGPoint(x:230,y:237),control:CGPoint(x:259,y:249))
            p.addLine(to:CGPoint(x:147,y:198))
            p.addQuadCurve(to:CGPoint(x:123,y:198),control:CGPoint(x:135,y:192))
            p.addLine(to:CGPoint(x:40,y:237))
            p.addQuadCurve(to:CGPoint(x:11,y:219),control:CGPoint(x:11,y:249))
            p.addLine(to:CGPoint(x:11,y:31))
            p.addQuadCurve(to:CGPoint(x:36,y:6),control:CGPoint(x:11,y:6));p.closeSubpath();return p
        }
        var p=Path()
        let n=a == .guarding ? 8 : a == .apps ? 6:4
        var pts=[CGPoint]()
        let step=CGFloat.pi/CGFloat(n)
        for i in 0..<n {
            let angle=CGFloat(2*i+1)*step
            let x:CGFloat=r.midX+cos(angle)*r.width*0.54
            let y:CGFloat=r.midY+sin(angle)*r.height*0.54
            pts.append(CGPoint(x:x,y:y))
        }
        func mid(_ i:Int)->CGPoint {let u=pts[i],v=pts[(i+1)%n];return .init(x:(u.x+v.x)/2,y:(u.y+v.y)/2)}
        p.move(to:mid(n-1))
        for i in 0..<n {
            let v=pts[i],w=mid(i)
            if a == .files {
                let c=CGPoint(x:v.x*1.29-r.midX*0.29,y:v.y*1.29-r.midY*0.29)
                let end=CGPoint(x:w.x*1.08-r.midX*0.08,y:w.y*1.08-r.midY*0.08)
                p.addCurve(to:end,control1:c,control2:c)
            } else {p.addArc(tangent1End:v,tangent2End:w,radius:33);p.addLine(to:w)}
        }
        p.closeSubpath();return p
    }
}
struct Glass:View {
    let a:Area
    var body:some View {
        ZStack {
            Gem(a:a).fill(LinearGradient(colors:[a.deep,a.tint,a.deep,a.tint.opacity(0.76),a.deep],startPoint:.leading,endPoint:.trailing)).offset(y:10)
            Gem(a:a).fill(a.deep)
            Gem(a:a).fill(LinearGradient(colors:[a.tint,a.tint.opacity(0.55),a.deep,a.tint.opacity(0.72)],startPoint:.topLeading,endPoint:.bottomTrailing))
                .overlay(RadialGradient(colors:[.white.opacity(0.48),.clear],center:UnitPoint(x:0.68,y:0.08),startRadius:0,endRadius:146).clipShape(Gem(a:a)))
                .overlay{LensFlare(a:a)}
                .overlay(Gem(a:a).stroke(LinearGradient(colors:[.white.opacity(0.85),a.tint.opacity(0.25),.white.opacity(0.54)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:2))
                .overlay(Gem(a:a).scale(0.955).stroke(.white.opacity(0.16),lineWidth:1))
                .overlay(Gem(a:a).stroke(a.tint.opacity(0.6),lineWidth:8).blur(radius:8))
            if a == .clean {
                ZStack {
                    Circle().fill(LinearGradient(colors:[.white,Color(0x89cc7c)],startPoint:.top,endPoint:.bottom)).frame(width:130)
                    ForEach([-1,1],id:\.self){i in Capsule().fill(a.tint).frame(width:25,height:20).offset(y:CGFloat(i)*35)}
                }.shadow(color:.black.opacity(0.42),radius:8,y:12)
            } else if a == .apps {AppMark()}
            else {
                Image(systemName:a.glyph).font(.system(size:126,weight:.bold))
                    .foregroundStyle(LinearGradient(colors:[.white,a.tint],startPoint:.top,endPoint:.bottom)).shadow(color:a.deep,radius:4,y:12)
            }
        }.frame(width:270,height:250).rotation3DEffect(.degrees(14),axis:(x:1,y:-0.4,z:0)).shadow(color:a.tint.opacity(0.4),radius:32)
    }
}
struct Hero:View {
    var a:Area
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var swing=false
    @State private var pass=0
    @State private var running=false
    @State var tilt=CGPoint.zero
    var body:some View {
        ZStack{
            if !reduce {LiquidLight(tint:a.tint,position:swing ? 1:-1).frame(width:320,height:240)}
            if a == .smart {DisplayArt(phase:swing ? 1:0)}
            else {Glass(a:a)
                .overlay{if !reduce {Shine(phase:swing ? 1:-1).frame(width:270,height:250).clipShape(Gem(a:a))}}
                .rotation3DEffect(.degrees(reduce ? 0:swing ? 9:-9),axis:(x:0.3,y:1,z:0),perspective:0.48)
                .rotationEffect(.degrees(reduce ? 0:swing ? 3:-3))
                .shadow(color:a.tint.opacity(0.35),radius:swing ? 32:19,y:14)}
        }.frame(width:335,height:258).offset(y:swing ? -4:2)
        .rotation3DEffect(.degrees(reduce ? 0:Double(tilt.x)*11),axis:(x:0,y:1,z:0),perspective:0.38)
        .rotation3DEffect(.degrees(reduce ? 0:Double(tilt.y) * -9),axis:(x:1,y:0,z:0),perspective:0.38)
        .onContinuousHover{event in
            guard !reduce else{return}
            withAnimation(.spring(duration:0.32,bounce:0.11)){
                switch event {
                case .active(let point):tilt=CGPoint(x:(point.x-167.5)/167.5,y:(point.y-129)/129)
                case .ended:tilt = .zero
                }
            }
        }
        .onHover{inside in
            if inside && !reduce && !running {pass+=1}
        }
        .task(id:pass){
            guard !reduce && !CommandLine.arguments[0].hasSuffix("/check") else{return}
            running=true
            defer {running=false}
            let duration=a == .smart ? 1.24:1.55
            withAnimation(.easeInOut(duration:duration)){swing=true}
            do {try await Task.sleep(for:.seconds(duration))} catch {return}
            withAnimation(.easeInOut(duration:duration)){swing=false}
            try? await Task.sleep(for:.seconds(duration))
        }
    }
}
struct Orb:View {
    var label:String
    var a:Area
    var busy=false
    var action:()->Void
    @State private var over=false
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        Button(action:action){
            ZStack {
                Circle().fill(a.deep)
                Circle().fill(RadialGradient(colors:[a.tint.opacity(0.42),a.tint.opacity(0.85),a == .smart ? Color(0xffb7e5):a.tint],center:UnitPoint(x:0.5,y:0.7),startRadius:4,endRadius:65))
                    .overlay(Circle().stroke(.white.opacity(0.72),lineWidth:1.4))
                    .shadow(color:a.tint.opacity(0.68),radius:over ? 29:20,y:-7)
                OrbHighlight(over:over)
                if busy {TimelineView(.animation(minimumInterval:1/30,paused:reduce)){time in
                    Circle().trim(from:0,to:0.31).stroke(.white,style:StrokeStyle(lineWidth:3,lineCap:.round)).padding(-4).rotationEffect(.degrees(reduce ? 0:time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1.4)*257))
                }}
                Text(label).font(.system(size:16,weight:.semibold)).contentTransition(.opacity)
            }.frame(width:87,height:87).contentShape(Circle()).scaleEffect(over && !reduce ? 1.055:1)
        }.buttonStyle(SpringButton()).onHover{over=$0}.animation(.easeOut(duration:0.16),value:over)
    }
}

struct SparkBurst:View {
    @Environment(\.accessibilityReduceMotion) var reduced
    @State var burst=false
    var body:some View {
        ZStack{
            if !reduced {
                ForEach(0..<20){i in
                    let angle=CGFloat(i)*2.39996
                    let r=burst ? CGFloat(100+i%5*21):38
                    Image(systemName:"sparkle").font(.system(size:CGFloat(6+i%9)))
                        .foregroundStyle(i%3==0 ? Color.mint:.white)
                        .rotationEffect(.degrees(burst ? 135:0))
                        .offset(x:cos(angle)*r,y:sin(angle)*r)
                        .opacity(burst ? 0:1)
                        .animation(.easeOut(duration:0.85).delay(Double(i%5)*0.045),value:burst)
                }
            }
        }.allowsHitTesting(false).onAppear{burst=true}
    }
}
