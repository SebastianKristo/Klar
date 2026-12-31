import SwiftUI

@MainActor final class MemoryCare:ObservableObject {
    @Published private(set) var busy=false
    @Published private(set) var result:String?
    static let purgeScript = #"do shell script "/usr/sbin/purge" with administrator privileges"#
    @Published var confirm=false
    @Published private(set) var measured:KlarMemoryChange?
    private static func sample() async -> [Int64] {
        var values=[Int64]()
        for _ in 0..<3 {values.append(klar_free_bytes());try? await Task.sleep(for:.milliseconds(85))}
        return values
    }
    func optimize(){
        measured=nil
        guard !busy else{return}
        busy=true
        result=nil
        FX.play("tap")
        FX.playing=FX.playing.filter{$0.value.isPlaying}
        Task {
            let amount=await Task.detached(priority:.utility){klar_release_unused()}.value
            result=amount>0 ? bytes(Int64(amount))+" frigjort i Klar":"Ingen ledige blokker å gi tilbake nå."
            busy=false
            if amount>0 {Self.record();FX.play("finish")}
        }
    }
    static func record(){
        let prefs=UserDefaults.standard
        prefs.set(prefs.integer(forKey:"memoryActions")+1,forKey:"memoryActions")
    }
    func flushFileCache(){
        guard !busy else{return}
        busy=true
        result=nil
        measured=nil
        let script=Self.purgeScript
        Task {
            let before=await Self.sample()
            let response=await Task.detached(priority:.utility){LocalResult.run("/usr/bin/osascript",["-e",script])}.value
            defer {busy=false}
            guard response.status==0 else{
                result=response.output.contains("-128") ? "Avbrutt." : "Kunne ikke tømme filbufferen."
                return
            }
            Self.record()
            try? await Task.sleep(for:.milliseconds(300))
            let after=await Self.sample()
            var change=KlarMemoryChange()
            if klar_memory_change(before+after,Int64(ProcessInfo.processInfo.physicalMemory),&change)==1 {
                measured=change
                result="Ledig RAM "+bytes(change.before)+" → "+bytes(change.after)
            }else{result="Filbuffer tømt. Ingen måledata."}
            FX.play("finish")
        }
    }
}

struct MemoryRelief:View {
    @ObservedObject var care:MemoryCare
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        VStack(alignment:.leading,spacing:8){
            HStack {
                Image(systemName:"memorychip").foregroundStyle(.mint)
                Text("Minne på Macen").fontWeight(.semibold)
                Spacer()
                if care.busy {ProgressView().controlSize(.small)}
                Button("Frigjør …"){care.confirm=true}.buttonStyle(.borderedProminent).tint(.indigo).disabled(care.busy)
            }
            Text(care.busy ? "Arbeider …":care.result ?? "Tøm systemets filbuffer i RAM uten å lukke apper.").font(.caption).opacity(0.9).fixedSize(horizontal:false,vertical:true)
            HStack {
                if let change=care.measured{
                    Text((change.delta>0 ? "+":change.delta<0 ? "−":"")+bytes(abs(change.delta))+" totalt").monospacedDigit().foregroundStyle(.mint).contentTransition(.numericText())
                }
                Spacer()
                Button("Bare Klar"){care.optimize()}.foregroundStyle(Color(0xaddfff)).disabled(care.busy)
            }.font(.caption)
        }.padding(13).background(.linearGradient(colors:[.mint.opacity(0.14),.indigo.opacity(0.19)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:14))
        .overlay(RoundedRectangle(cornerRadius:14).stroke(.mint.opacity(0.2)))
        .animation(reduced ? nil:.easeOut(duration:0.28),value:care.result)
    }
}

struct MemoryConfirmation:ViewModifier {
    @ObservedObject var care:MemoryCare
    func body(content:Content)->some View{
        content.confirmationDialog("Frigjøre systemets filbuffer i RAM?",isPresented:$care.confirm,titleVisibility:.visible){
            Button("Frigjør minne"){care.flushFileCache()}
            Button("Avbryt",role:.cancel){}
        }message:{Text("macOS ber om administratorgodkjenning. Ingen apper lukkes. Filer kan åpne tregere etterpå. Endringen i ledig RAM gjelder hele Macen og påvirkes også av andre apper.")}
    }
}
