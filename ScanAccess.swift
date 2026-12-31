import SwiftUI

struct ScanAccess:View {
    @ObservedObject var m:Model
    @State private var show=false
    var body:some View {
        if m.denied.isEmpty {
            Text("\(m.skipped) oppføringer kunne ikke leses.").font(.caption).foregroundStyle(.yellow)
        } else {
            Button {show=true} label:{
                Label("\(m.skipped) hoppet over · Vis tilgang",systemImage:"lock.trianglebadge.exclamationmark")
            }.buttonStyle(.plain).font(.caption.bold()).foregroundStyle(.yellow)
            .popover(isPresented:$show){
                VStack(alignment:.leading,spacing:12){
                    Text("Tilgang mangler til \(m.denied.count) mapper").font(.headline)
                    Text("macOS avviste lesing. Sjekk Full disktilgang for Klar, og start appen på nytt hvis macOS ber om det. Andre filrettigheter kan også begrense tilgang.").fixedSize(horizontal:false,vertical:true)
                    ScrollView{
                        VStack(alignment:.leading,spacing:8){
                            ForEach(m.denied,id:\.self){path in
                                Text((path as NSString).abbreviatingWithTildeInPath).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(maxHeight:210)
                    HStack {
                        Button("Full disktilgang ↗"){openLink("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")}
                        Spacer()
                        Button("Skann på nytt"){show=false;m.scan(m.retryTarget)}.disabled(m.moving || m.stage != nil || !m.selected.isEmpty)
                    }
                }.padding(18).frame(width:425)
            }
        }
    }
}
