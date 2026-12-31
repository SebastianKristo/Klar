import SwiftUI

struct FanReading {
    var rpm:Int32 = -1,limit:Int32 = -1,mode:Int32 = -1
    static func read()->Self{
        var r:Int32 = -1,l:Int32 = -1,m:Int32 = -1
        klar_fan(&r,&l,&m)
        return Self(rpm:r,limit:l,mode:m)
    }
}
struct LiveMonitor:View {
    let data:Reading
    let close:()->Void
    var embedded=false
    var select:((Int)->Void)?
    @State private var cpu=false
    @State private var selected:Int32?
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View {
        if embedded {
            dashboard.monospacedDigit().contentTransition(.numericText()).buttonStyle(.plain)
        } else { fullMonitor }
    }
    var fullMonitor:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{
                Label("Systemoversikt",systemImage:"waveform.path.ecg").font(.title3.bold())
                Spacer()
                Button(action:close){Image(systemName:"xmark.circle.fill")}.help("Lukk")
            }
            if CommandLine.arguments[0].hasSuffix("/check") {dashboard}
            else {ScrollView{dashboard.padding(.bottom,8)}}
        }.padding(15).monospacedDigit().contentTransition(.numericText()).buttonStyle(.plain)
    }
    var dashboard:some View {
        VStack(spacing:9){
            VitalGrid(data:data,select:select)
            if let select {
                Button {select(2)} label:{PowerCard(data:data).monitorCard(.mint)}.help("Batteri og lader")
            } else {PowerCard(data:data).monitorCard(.mint)}
            VStack(spacing:9){
                HStack{
                    Text("Toppapper").fontWeight(.semibold)
                    Spacer()
                    Button(cpu ? "Minne":"Minne ↓"){cpu=false}.foregroundStyle(cpu ? Color.white.opacity(0.72):.mint).frame(width:84)
                    Button(cpu ? "CPU % ↓":"CPU %"){cpu=true}.foregroundStyle(cpu ? Color.mint:.white.opacity(0.72)).frame(width:62)
                    Color.clear.frame(width:18,height:1)
                }
                let rows=data.leaders(cpu:cpu)
                ForEach(rows,id:\.3){app in
                    HStack{
                        if let icon=data.appIcons[app.3]{Image(nsImage:icon).resizable().frame(width:17,height:17)}
                        Text(app.0).lineLimit(1)
                        Spacer()
                        Text(bytes(app.2)).frame(width:84,alignment:.trailing)
                        Text(data.processTicks.isEmpty || app.1<0 ? "–":String(format:"%.1f",app.1))
                            .foregroundStyle(app.1>=100 ? Color(0xff808c):app.1>=50 ? .orange:.white)
                            .frame(width:62,alignment:.trailing)
                        Button{selected=app.3}label:{Image(systemName:"ellipsis").frame(width:18,height:20).contentShape(Rectangle())}
                        .popover(isPresented:Binding(get:{selected==app.3},set:{if !$0{selected=nil}})){
                            VStack(alignment:.leading,spacing:14){
                            Text(app.0).fontWeight(.semibold)
                            Button("Vis i Finder"){
                                if let url=NSRunningApplication(processIdentifier:app.3)?.bundleURL {NSWorkspace.shared.activateFileViewerSelecting([url])}
                            }
                            Button("Kopier PID"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(String(app.3),forType:.string)}
                            }.padding()
                        }
                    }.frame(height:21)
                }
                Text("Med underprosesser · 100 % CPU tilsvarer én kjerne").font(.caption).opacity(0.68)
            }.monitorCard(Color(0xb99aff)).animation(reduced ? nil:.spring(duration:0.36,bounce:0.08),value:cpu)
            QuickControls(data:data)
        }
    }
}
extension View {
    func monitorCard(_ tint:Color)->some View{
        padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(.linearGradient(colors:[tint.opacity(0.15),.white.opacity(0.055)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).strokeBorder(
                LinearGradient(colors:[.white.opacity(0.24),tint.opacity(0.14),.white.opacity(0.06)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.85)
                .allowsHitTesting(false))
    }
}
struct LiveSheet:View {
    @ObservedObject var care:MemoryCare
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduced
    @State var snapshot=Reading()
    var body:some View{
        VStack(spacing:0){
            LiveMonitor(data:snapshot,close:{dismiss()}).frame(width:435,height:530)
            MemoryRelief(care:care).padding(.horizontal,18).padding(.bottom,16)
        }.frame(width:435).modifier(MemoryConfirmation(care:care))
            .background(.linearGradient(colors:[Color(0x331873),Color(0x080326)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .foregroundStyle(.white).preferredColorScheme(.dark)
            .task{
                while !Task.isCancelled {
                    let old=snapshot
                    let fresh=await Task.detached(priority:.utility){Reading.read(previous:old)}.value
                    guard !Task.isCancelled else{return}
                    withAnimation(reduced ? nil:.easeOut(duration:0.32)){snapshot=fresh}
                    try? await Task.sleep(for:.seconds(2))
                }
            }
    }
}
