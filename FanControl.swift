import SwiftUI

enum FanProfile:String,CaseIterable {
    case auto="Auto",cool="Cool",max="Max"
    var code:UInt32 {self == .auto ? 0:self == .cool ? 1:2}
    var hint:String {
        switch self {
        case .auto:return "La macOS styre viftene"
        case .cool:return "Minst 40 % og aldri lavere enn ved start. Øker ved varm maskin."
        case .max:return "Bruk viftens maskinvaregrense"
        }
    }
}

@MainActor final class FanControl:ObservableObject {
    static let shared=FanControl()
    @Published private(set) var active:FanProfile?
    @Published private(set) var pending:FanProfile?
    @Published private(set) var message:String?
    @Published private(set) var supported=false
    private var requested=FanProfile.auto
    private var running=false
    private var heartbeat:Task<Void,Never>?
    private var checking=false
    private var started:Date?
    private init(){
        NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in
            Task{@MainActor in if let self,self.running {self.choose(.auto)}}
        }
    }
    func refresh() async {
        guard !checking,!running else{return}
        checking=true
        let value=await Task.detached{FanReading.read()}.value
        checking=false
        guard !running else{return}
        supported=value.rpm>=0 && value.limit>0 && (value.mode==0 || value.mode==1)
        active=value.mode==0 ? .auto:nil
    }
    private func pulse(){
        let reply=klar_fan_order(requested.code,UInt32(ProcessInfo.processInfo.thermalState.rawValue))
        if reply>0 && reply==requested.code {
            active=requested;pending=nil
            if started==nil {started=Date()}
            let left=max(0,900-Int(Date().timeIntervalSince(started!)))
            message=String(format:"Auto om %d:%02d",left/60,left%60)
        }
    }
    func choose(_ profile:FanProfile){
        guard supported || (running && profile == .auto) else{return}
        if !running && profile == .auto && active == .auto {message=nil;return}
        if !running && profile != .auto && active==nil {message="Velg Auto først";return}
        if !running && Bundle.main.bundleURL.path != "/Applications/Klar.app" {message="Installer i Programmer";return}
        requested=profile;pending=profile;message=nil
        pulse()
        guard !running else{return}
        running=true
        heartbeat=Task{
            while !Task.isCancelled {
                pulse()
                try? await Task.sleep(for:.milliseconds(750))
            }
        }
        Task{
            let result=await Task.detached(priority:.userInitiated){klar_fan_session()}.value
            heartbeat?.cancel();heartbeat=nil
            pending=nil;active=nil;started=nil;running=false
            switch result {
            case 0:message=nil
            case 1:message="Ikke godkjent"
            case 2:message="SMC avviste valget"
            default:message="Sjekk viftemodus"
            }
            await refresh()
            if result != 1 && active != .auto {message="Sjekk Auto-modus"}
        }
    }
}
struct FanButtons:View {
    var compact=false
    @ObservedObject private var control=FanControl.shared
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Namespace private var selection
    var body:some View {
        VStack(alignment:.leading,spacing:5){
            HStack(spacing:compact ? 4:6){
                ForEach(FanProfile.allCases,id:\.self){profile in
                    Button{control.choose(profile)}label:{
                        Text(profile.rawValue).font(.system(size:compact ? 11:13,weight:.semibold))
                            .padding(.horizontal,compact ? 3:14).frame(maxWidth:compact ? .infinity:nil).frame(height:compact ? 23:30)
                            .background{
                                if control.active==profile {
                                    Capsule().fill(.linearGradient(colors:[Color(0x9270fa),Color(0x6651bf)],startPoint:.topLeading,endPoint:.bottomTrailing))
                                        .matchedGeometryEffect(id:"selected",in:selection)
                                } else {Capsule().fill(.white.opacity(0.105))}
                            }.contentShape(Capsule())
                    }.disabled(!control.supported || (control.pending != nil && profile != .auto) || (control.active==nil && profile != .auto))
                    .help(profile.hint+" · Maks 15 minutter. Krever administrator ved start.")
                    .accessibilityAddTraits(control.active==profile ? .isSelected:[])
                }
                if !compact {Spacer()}
            }.animation(reduce ? nil:.spring(duration:0.28,bounce:0.07),value:control.active)
            Text(control.pending.map{"Venter på "+$0.rawValue+" …"} ?? control.message ?? (!control.supported ? "Styring utilgjengelig":control.active == .auto ? "Styres av macOS":"Manuell · velg Auto"))
                .font(.system(size:compact ? 10:12)).lineLimit(1).minimumScaleFactor(0.85).opacity(0.84)
        }.buttonStyle(.plain).task{
            while !Task.isCancelled {
                await control.refresh()
                try? await Task.sleep(for:.seconds(4))
            }
        }
    }
}
