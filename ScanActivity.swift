import SwiftUI

struct ScanActivity:View {
    @ObservedObject var m:Model
    let open:()->Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var stage:Area {m.stage ?? m.area}
    private var plan:[Area] {m.area == .smart ? parts.filter{m.modules.contains($0)}:[m.area]}
    private var step:Int {plan.firstIndex(of:stage) ?? 0}
    private var title:String {
        if m.moving {return m.stopAfterItem ? "Stopper etter gjeldende fil":"Flytter til papirkurven"}
        if m.done {return "Skanningen er ferdig"}
        return "Skanner · "+stage.title
    }
    private var subtitle:String {
        if m.moving {return "\(m.moved) av \(m.moveQueue.count) behandlet"}
        if m.done {return "\(m.rows.count) treff · \(m.skipped) hoppet over"}
        return "Trinn \(step+1) av \(max(1,plan.count)) · \(m.inspected) kontroller"
    }
    var body:some View {
        VStack(alignment:.leading,spacing:9){
            Text(m.area.title).font(.system(size:15,weight:.medium)).padding(.leading,6)
            VStack(spacing:11){
                HStack(spacing:14){
                    ZStack{
                        Circle().fill(stage.tint.opacity(0.3).gradient)
                        Image(systemName:m.moving ? "trash.fill":m.done ? "checkmark":stage.glyph).font(.system(size:18,weight:.medium)).contentTransition(.symbolEffect(.replace))
                        if !m.done && !reduce {
                            TimelineView(.animation(minimumInterval:1/24)){time in
                                Circle().trim(from:0,to:0.32).stroke(.white,style:StrokeStyle(lineWidth:2,lineCap:.round))
                                    .rotationEffect(.degrees(time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1.2)*300))
                            }
                        }
                    }.frame(width:38,height:38).shadow(color:stage.tint.opacity(0.4),radius:6)
                    VStack(alignment:.leading,spacing:4){
                        Text(title).fontWeight(.semibold).lineLimit(1)
                        Text(subtitle).font(.callout).monospacedDigit().contentTransition(.numericText()).opacity(0.74)
                    }
                    Spacer()
                }
                if m.moving {
                    GeometryReader{g in
                        Capsule().fill(.white.opacity(0.12)).overlay(alignment:.leading){
                            Capsule().fill(.mint).frame(width:g.size.width*CGFloat(m.moved)/CGFloat(max(m.moveQueue.count,1)))
                        }
                    }.frame(height:4)
                } else {
                    HStack(spacing:4){
                        ForEach(Array(plan.enumerated()),id:\.offset){i,a in
                            Capsule().fill(m.done || i<step ? Color.mint:i==step ? a.tint:.white.opacity(0.14)).frame(height:4)
                        }
                    }
                }
                HStack{
                    if m.stage != nil {Button("Stopp"){m.reset(m.area)}}
                    else if m.moving {Button("Stopp"){m.stopAfterItem=true}.disabled(m.stopAfterItem || m.moved+1>=m.moveQueue.count)}
                    Spacer()
                    Button(m.moving ? "Vis opprydding":m.done ? "Vis resultater":"Vis skanning",action:open)
                }.buttonStyle(.bordered)
            }.padding(13).frame(maxWidth:.infinity,minHeight:122)
             .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:13))
             .background(.linearGradient(colors:[stage.tint.opacity(0.23),.clear],startPoint:.leading,endPoint:.trailing),in:RoundedRectangle(cornerRadius:13))
        }.padding(.top,14).animation(reduce ? nil:.spring(duration:0.33),value:m.stage)
    }
}
