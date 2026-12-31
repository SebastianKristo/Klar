import SwiftUI

// The reflective band stays in the local coordinate space of the curved display.
struct ScreenPolish:View,Animatable {
    var phase:Double
    var animatableData:Double {get{phase} set{phase=newValue}}
    var body:some View {
        Canvas {ctx,size in
            let t=1-2*phase
            let x=168+119*t
            var field=Path()
            field.move(to:CGPoint(x:x-19*t,y:0))
            field.addLine(to:CGPoint(x:x+30*t,y:171))
            field.addLine(to:CGPoint(x:335,y:171))
            field.addLine(to:CGPoint(x:335,y:0));field.closeSubpath()
            ctx.fill(field,with:.linearGradient(Gradient(colors:[.white.opacity(0.28),Color(0xed75eb).opacity(0.14),.clear]),startPoint:.init(x:x,y:0),endPoint:.init(x:x+145,y:164)))
            for n in 0..<3 {
                let y=CGFloat(32+n*21)
                var arc=Path()
                arc.move(to:CGPoint(x:0,y:y))
                arc.addQuadCurve(to:CGPoint(x:335,y:y),control:CGPoint(x:166,y:y+90))
                ctx.stroke(arc,with:.linearGradient(Gradient(colors:[.clear,.white.opacity(0.24),.clear]),startPoint:.init(x:x-34,y:0),endPoint:.init(x:x+92,y:0)),lineWidth:n==0 ? 3:1)
            }
        }.clipShape(PanelShape()).allowsHitTesting(false)
    }
}

struct LensFlare:View {
    let a:Area
    var body:some View {
        ZStack{
            Gem(a:a).stroke(.linearGradient(colors:[.white.opacity(0.9),a.tint.opacity(0.22),.white.opacity(0.45),a.tint],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:2.2)
            Gem(a:a).stroke(.white.opacity(0.17),lineWidth:10).blur(radius:6).clipShape(Gem(a:a))
            Ellipse().fill(.white.opacity(0.12)).frame(width:360,height:140).rotationEffect(.degrees(-24)).offset(x:-55,y:-103)
        }.frame(width:270,height:250).clipShape(Gem(a:a)).allowsHitTesting(false)
    }
}
struct OrbHighlight:View {
    let over:Bool
    var body:some View {
        ZStack {
            Ellipse().fill(.linearGradient(colors:[.white.opacity(over ? 0.52:0.28),.clear],startPoint:.top,endPoint:.bottom))
                .frame(width:63,height:33).offset(y:-22)
            Circle().stroke(.linearGradient(colors:[.white,.white.opacity(0.15),.white.opacity(0.6)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1.5)
            Circle().stroke(.white.opacity(0.24),lineWidth:4).blur(radius:4)
        }.clipShape(Circle()).allowsHitTesting(false)
    }
}

struct ModuleMotion:ViewModifier {
    let hidden:Bool
    func body(content:Content)->some View {
        content.rotation3DEffect(.degrees(hidden ? -16:0),axis:(x:0.1,y:1,z:0),anchor:.leading,perspective:0.26)
            .opacity(hidden ? 0:1).offset(x:hidden ? 34:0)
    }
}
