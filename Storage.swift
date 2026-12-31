import SwiftUI

struct DiskPlot:View {
    let data:Reading
    @Environment(\.accessibilityReduceMotion) var reduced
    @State private var ready=false
    @State private var hovering=false
    var disk:KlarCapacity { data.storage }
    var change:String {
        (disk.change>0 ? "+":disk.change<0 ? "−":"")+bytes(abs(disk.change))
    }
    func stat(_ label:String,_ value:String,_ color:Color)->some View {
        HStack(spacing:9){
            Capsule().fill(color).frame(width:4,height:33)
            VStack(alignment:.leading,spacing:2) {
                Text(value).font(.system(size:16,weight:.semibold)).monospacedDigit().contentTransition(.numericText())
                Text(label).opacity(0.72)
            }
        }.lineLimit(1).minimumScaleFactor(0.78)
    }
    var body:some View {
        if disk.total>0 {
            HStack(spacing:32){
                ZStack {
                    let gradient=AngularGradient(colors:[Color(0x70ebff),Color(0x7682ff),Color(0xbb73ff),Color(0xff8fba),Color(0xffce94)],center:.center)
                    Circle().stroke(.white.opacity(0.11),lineWidth:15)
                    Circle().trim(from:0,to:ready || reduced ? disk.fraction:0)
                        .stroke(gradient,style:StrokeStyle(lineWidth:15,lineCap:.round))
                        .rotationEffect(.degrees(-90)).shadow(color:.purple.opacity(0.48),radius:8)
                    Circle().stroke(.white.opacity(0.32),style:StrokeStyle(lineWidth:4,dash:[1,7])).padding(15)
                    VStack(spacing:4){
                        Image(systemName:"internaldrive.fill").font(.title2).foregroundStyle(.linearGradient(colors:[.white,.purple],startPoint:.top,endPoint:.bottom))
                        Group {
                            if hovering {Text(disk.fraction,format:.percent.precision(.fractionLength(1)))}
                            else {Text(bytes(disk.free))}
                        }.font(.system(size:22,weight:.semibold)).monospacedDigit().contentTransition(.numericText())
                        Text(hovering ? "i bruk":"ledig").opacity(0.75)
                    }
                }.frame(width:176,height:176).padding(10).contentShape(Circle())
                .scaleEffect(hovering && !reduced ? 1.035:1)
                .onHover{over in withAnimation(reduced ? nil:.easeOut(duration:0.18)){hovering=over}}
                .onAppear{withAnimation(reduced ? nil:.easeOut(duration:0.64)){ready=true}}
                VStack(alignment:.leading,spacing:17){
                    stat("Brukt",bytes(disk.used),Color(0xbc91ff))
                    stat("Ledig",bytes(disk.free),Color(0x81e4ff))
                    stat("Kapasitet",bytes(disk.total),.white.opacity(0.52))
                }
                Spacer(minLength:0)
            }.padding(.vertical,4)
            HStack(spacing:10){
                stat("Endring i ledig plass",change,.mint).frame(maxWidth:.infinity,alignment:.leading)
                stat("Minst ledig",bytes(disk.minimum),.orange).frame(maxWidth:.infinity,alignment:.leading)
            }.padding(14).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
            Text("Målt siden menyen ble åpnet. Alle programmer kan påvirke tallene.").font(.caption).opacity(0.7).fixedSize(horizontal:false,vertical:true)
            if disk.deficit>0 {
                Label("Frigjør "+bytes(disk.deficit)+" for å nå 10 % ledig plass.",systemImage:"exclamationmark.circle.fill").foregroundStyle(Color(0xffce94))
            }
        } else {Text("Venter på informasjon om disken …")}
    }
}

struct StorageActions:View {
    let scan:()->Void
    let lens:()->Void
    @State private var hot:String?
    @Environment(\.accessibilityReduceMotion) var reduced
    func row(_ name:String,_ hint:String,_ icon:String,_ color:Color,_ action:@escaping ()->Void)->some View {
        Button(action:action){
            HStack(spacing:12){
                Image(systemName:icon).font(.title2).foregroundStyle(color).frame(width:36,height:36)
                    .background(color.opacity(0.17),in:RoundedRectangle(cornerRadius:10))
                VStack(alignment:.leading,spacing:3){
                    Text(name).fontWeight(.semibold)
                    Text(hint).font(.caption).opacity(0.72)
                }
                Spacer()
                Image(systemName:"chevron.right").opacity(0.7).offset(x:hot==name && !reduced ? 3:0)
            }.padding(12).background(.white.opacity(hot==name ? 0.16:0.08),in:RoundedRectangle(cornerRadius:14))
            .overlay(RoundedRectangle(cornerRadius:14).stroke(color.opacity(hot==name ? 0.45:0.12)))
        }.onHover{inside in withAnimation(reduced ? nil:.easeOut(duration:0.16)){hot=inside ? name:nil}}
    }
    var body:some View {
        Text("Administrer lagring").font(.system(size:16,weight:.semibold))
        row("Opprydding","Skann etter hurtigbuffer og logger","sparkles",.mint,scan)
        row("Plasslinse","Se hvilke mapper som tar mest plass","circle.hexagongrid.fill",Color(0xc8a2ff),lens)
    }
}
