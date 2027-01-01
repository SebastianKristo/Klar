import SwiftUI

struct ScanAccess:View {
    @ObservedObject var m:Model
    @State private var show=false
    @State private var checks=[String:UInt32]()
    @State private var checking=false
    private func status(_ code:UInt32)->String {
        switch code {
        case 1: return "Lesbar"
        case 2: return "Avvist"
        case 3: return "Finnes ikke"
        default: return "Uavklart"
        }
    }
    var body:some View {
        if m.denied.isEmpty {
            Text("\(m.skipped) oppføringer kunne ikke leses.").font(.caption).foregroundStyle(.yellow)
        } else {
            Button {show=true} label:{
                Label("\(m.skipped) hoppet over · Vis tilgang",systemImage:"lock.trianglebadge.exclamationmark")
            }.buttonStyle(.plain).font(.caption.bold()).foregroundStyle(.yellow)
            .popover(isPresented:$show){
                VStack(alignment:.leading,spacing:12){
                    Text("Avvist ved siste skanning · \(m.denied.count) mapper").font(.headline)
                    Text("macOS avviste lesing. Sjekk Full disktilgang for Klar, og start appen på nytt hvis macOS ber om det. Andre filrettigheter kan også begrense tilgang.").fixedSize(horizontal:false,vertical:true)
                    ScrollView{
                        VStack(alignment:.leading,spacing:8){
                            ForEach(m.denied,id:\.self){path in
                                HStack(alignment:.top) {
                                    Text((path as NSString).abbreviatingWithTildeInPath)
                                        .font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                                    Spacer()
                                    if let code=checks[path] {
                                        Text(status(code)).font(.caption.bold()).fixedSize()
                                            .foregroundStyle(code==1 ? Color.green : Color.yellow)
                                    }
                                }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:210)
                    HStack {
                        Button("Full disktilgang ↗"){openLink("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")}
                        Spacer()
                        Button(checking ? "Tester …":"Test tilgang"){checking=true}
                            .disabled(checking)
                        Button("Skann på nytt"){show=false;m.scan(m.retryTarget)}.disabled(m.moving || m.stage != nil || !m.selected.isEmpty)
                    }
                }.padding(18).frame(width:490)
                .task(id:checking){
                    guard checking else{return}
                    let paths=m.denied
                    let results=await Task.detached(priority:.utility){
                        var result=[String:UInt32]()
                        for path in paths {result[path]=path.withCString{klar_directory_access($0)}}
                        return result
                    }.value
                    if !Task.isCancelled && m.denied==paths {checks=results;checking=false}
                }
                .onDisappear {checking=false;checks.removeAll()}
            }
        }
    }
}
