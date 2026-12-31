import SwiftUI
extension Reading {
    var percent:Int? {Int(charge.filter(\.isNumber))}
    var flow:String {
        guard let w=battery.watts else{return power}
        let amount=abs(w).formatted(.number.locale(Locale(identifier:"nb_NO")).precision(.fractionLength(1)))+" W"
        return abs(w)<0.05 ? "I balanse · 0 W":(w<0 ? "Tappes ":"Lader ")+amount
    }
    mutating func updateEnergy(){
        externalPower=battery.connected ?? externalPower
        guard let w=battery.watts else{return}
        if externalPower && w<=0.05 {power="Tilkoblet strøm"}
        if !externalPower && power.hasPrefix("Fulladet") {power="På batteri"}
    }
}
struct PowerCard:View {
    let data:Reading
    func ring(_ icon:String,_ n:Int,_ name:String)->some View{
        ZStack{
            Circle().stroke(.white.opacity(0.12),lineWidth:3.5)
            Circle().trim(from:0,to:CGFloat(max(0,min(100,n)))/100).stroke(n<=20 ? Color.orange:.mint,style:StrokeStyle(lineWidth:3.5,lineCap:.round)).rotationEffect(.degrees(-90))
            Image(systemName:icon).font(.system(size:13)).opacity(0.82)
        }.frame(width:34,height:34).help(name+" · \(n) %").accessibilityLabel(name+" \(n) %")
    }
    var body:some View{
        let b=data.battery
        VStack(alignment:.leading,spacing:5){
            HStack{
                Image(systemName:"battery.75percent").foregroundStyle((data.percent ?? 100)<20 ? .orange:.mint)
                Text("Batteri").bold()
                if let n=b.cycles {Text("\(n) sykluser").opacity(0.75)}
                Spacer()
                if let n=b.capacity {Text("\(n) % helse").font(.caption.bold()).padding(.horizontal,6).padding(.vertical,3).background(.white.opacity(0.11),in:RoundedRectangle(cornerRadius:6))}
            }
            HStack(spacing:9){
                Text(data.charge).font(.system(size:27,weight:.bold,design:.rounded))
                if data.externalPower,let w=b.adapter {
                    Label("\(w) W",systemImage:"bolt.fill").font(.system(size:15,weight:.semibold)).foregroundStyle(.yellow).help("Laderens oppgitte effekt")
                }
                Spacer()
                if let n=data.percent {ring("laptopcomputer",n,"Mac")}
                ForEach(data.monitor.accessories.prefix(2),id:\.name){item in ring(item.icon,item.percent,item.name)}
            }
            Text((data.externalPower && b.watts != nil ? "Tilkoblet · ":"")+data.flow).lineLimit(1).font(.system(size:13,weight:.medium)).opacity(0.82)
        }.monospacedDigit().contentTransition(.numericText())
    }
}
