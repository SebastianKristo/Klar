import SwiftUI

struct CleanupProgress:View {
    let processed:Int,total:Int,name:String,stopping:Bool
    let stop:()->Void
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var start=Date()
    var fraction:CGFloat {CGFloat(processed)/CGFloat(max(total,1))}
    var body:some View {
        VStack(spacing:13){
            ZStack{
                if !reduced {
                    TimelineView(.animation(minimumInterval:1/30,paused:stopping)){time in
                        let elapsed=time.date.timeIntervalSince(start)
                        Canvas{c,s in
                            for i in 0..<32 {
                                let t=(elapsed*0.58+Double(i)*0.618).truncatingRemainder(dividingBy:1)
                                let angle=Double(i)*2.4+1.9*t*t
                                let radius=56+110*pow(1-t,2)
                                let x=s.width/2+cos(angle)*radius*1.45
                                let y=s.height/2+sin(angle)*radius*0.68
                                let width=2+Double(i%5)
                                let rect=CGRect(x:x,y:y,width:width,height:width)
                                c.fill(Path(ellipseIn:rect),with:.color((i%3==0 ? Color.mint:.white).opacity(sin(t * .pi)*0.8)))
                            }
                        }
                    }.accessibilityHidden(true)
                }
                Circle().fill(.linearGradient(colors:[Color(0xb881ff),Color(0x4921a4),Color(0x1c0f59)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .overlay(Circle().stroke(.white.opacity(0.44),lineWidth:1))
                    .shadow(color:.purple.opacity(0.65),radius:18)
                    .frame(width:118,height:118)
                Image(systemName:"trash.fill").font(.system(size:52)).foregroundStyle(.linearGradient(colors:[.white,Color(0xdcc4ff)],startPoint:.top,endPoint:.bottom)).shadow(color:.black.opacity(0.4),radius:4,y:6)
                ZStack{
                    Circle().stroke(.white.opacity(0.16),lineWidth:4)
                    Circle().trim(from:0,to:fraction).stroke(.mint,style:StrokeStyle(lineWidth:4,lineCap:.round)).rotationEffect(.degrees(-90))
                }.frame(width:134,height:134)
            }.frame(height:226)
            Text(stopping ? "Stopper etter dette elementet …":"Flytter til papirkurven …").font(.system(size:24,weight:.medium))
            Text(name).lineLimit(1).truncationMode(.middle).opacity(0.75)
            Text("\(processed) av \(total) behandlet").monospacedDigit().contentTransition(.numericText())
            Button("Stopp",action:stop).controlSize(.large).disabled(stopping || processed+1>=total).padding(.top,4)
        }.padding(.bottom,20).frame(width:650,height:440)
        .foregroundStyle(.white).background(RadialGradient(colors:[Color(0x713c9f),Color(0x271452),Color(0x0c0730)],center:UnitPoint(x:0.5,y:0.28),startRadius:20,endRadius:370))
        .animation(reduced ? nil:.easeOut(duration:0.23),value:processed)
    }
}
