import SwiftUI
import ServiceManagement

struct Guide:View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.accessibilityReduceMotion) var reduce
    @State var page=0
    @State private var status=[String:String]()
    @State private var fanInfo=false
    @State private var mail=""
    let locations=[("Downloads","Nedlastinger","Smart pleie og standard filsøk"),("Documents","Dokumenter","Når du skanner dokumentene dine"),("Desktop","Skrivebord","Når du skanner skrivebordet")]
    func check(_ key:String){
        status[key]="Sjekker …"
        Task {
            let result=await Task.detached {
                do {
                    _=try fm.contentsOfDirectory(atPath:home.appendingPathComponent(key).path)
                    return "Kan leses"
                } catch {return "Ikke tilgjengelig"}
            }.value
            status[key]=result
        }
    }
    func row(_ kind:Int,_ icon:String,_ title:String,_ note:String,_ action:String,_ run:@escaping ()->Void)->some View {
        HStack(spacing:13){
            Prism(kind:kind,symbol:icon,size:39)
            VStack(alignment:.leading,spacing:3){
                Text(title).font(.system(size:14,weight:.semibold))
                Text(note).font(.system(size:12)).opacity(0.76).fixedSize(horizontal:false,vertical:true)
            }
            Spacer()
            Button(action,action:run).buttonStyle(FrostButton()).accessibilityLabel(title+" – "+action)
        }.padding(.horizontal,14).frame(height:70).frost(14)
    }
    var body:some View{
        VStack(alignment:.leading,spacing:12){
            HStack{
                Text("KLAR   /   \(page+1) AV 3").tracking(1.7).font(.caption.bold()).opacity(0.75)
                Spacer()
                Button("Hopp over"){dismiss()}.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }
            Text(["Velkommen til Klar","Valgfrie tilganger","Valgfrie tillegg"][page]).font(.system(size:32,weight:.semibold))
            Text(["Nødvendig for filsøk • Klar må kunne lese mappen du skanner. Testen ber om tilgang ved behov. Ingen filer endres.","Disse tilgangene er kun for tilleggsfunksjoner. Slå på Klar i Systeminnstillinger hvis du ønsker å bruke dem.","Velg selv om Klar skal starte automatisk. Du kan endre valgene senere i Innstillinger."][page]).font(.body).opacity(0.82).frame(height:38,alignment:.topLeading)
            VStack(alignment:.leading,spacing:9){
                if page==0 {
                    ForEach(locations.indices,id:\.self){i in
                        let item=locations[i]
                        row([4,5,6][i],["arrow.down","doc.fill","desktopcomputer"][i],item.1,item.2+(status[item.0].map{" · "+$0} ?? ""),"Test tilgang"){check(item.0)}
                    }
                    Button("Åpne Filer og mapper i Systeminnstillinger ↗"){openLink("x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")}.buttonStyle(.plain).padding(.top,6)
                } else if page==1 {
                    row(3,"externaldrive.fill","Full disktilgang","Gir bred tilgang til beskyttede data. Kun for utvidet skanning, blant annet e-postvedlegg.","Innstillinger"){openLink("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")}
                    row(5,"fanblades.fill","Viftestyring","Klar ber om administratorgodkjenning når du velger Cool eller Max. Auto er standard.","Les mer"){fanInfo=true}
                    row(4,"envelope.fill","Apple Mail","Åpner Mail og ber om automatisering for arbeid med valgte meldinger.","Test Mail"){
                        var error:NSDictionary?
                        let response=NSAppleScript(source:"tell application id \"com.apple.mail\" to get version")?.executeAndReturnError(&error)
                        mail=response?.stringValue != nil ? "Mail svarte på testen.":"Kunne ikke kontakte Mail. Sjekk Automatisering."
                    }
                    Button(mail.isEmpty ? "Åpne Automatisering ↗":mail){openLink("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")}.buttonStyle(.plain)
                } else {
                    VStack(alignment:.leading,spacing:14){
                        StartupOption()
                        Divider()
                        DailyOption().disabled(!Shield.available && DailyOption.agent.status != .enabled)
                        if !Shield.available {Text("Installer ClamAV for å bruke virussøk.").foregroundStyle(.yellow)}
                    }.padding(16).frost()
                    Text("Administratorgodkjenning blir bare etterspurt når du velger en systemhandling som krever det, for eksempel tømming av systemets filbuffer.").font(.callout).opacity(0.8)
                    Button("Påloggingsobjekter og bakgrunnsaktivitet ↗"){SMAppService.openSystemSettingsLoginItems()}.buttonStyle(.plain)
                }
            }.id(page).transition(reduce ? .opacity:.opacity.combined(with:.offset(x:12))).frame(maxWidth:.infinity,alignment:.leading)
            Spacer(minLength:0)
            HStack{
                ForEach(0..<3){i in Capsule().fill(.white.opacity(page==i ? 1:0.27)).frame(width:page==i ? 25:7,height:6)}
                Spacer()
                if page>0 {Button("Tilbake"){page-=1}.buttonStyle(FrostButton())}
                Button(page==2 ? "Åpne Klar":"Neste"){if page==2{dismiss()}else{page+=1}}.buttonStyle(FrostButton(primary:true)).keyboardShortcut(.defaultAction)
            }
        }.padding(26).frame(width:610,height:506).background{ModuleSky(area:page==1 ? .cloud:.apps)}
        .preferredColorScheme(.dark).foregroundStyle(.white).animation(reduce ? nil:.easeOut(duration:0.22),value:page)
        .alert("Viftestyring i Klar",isPresented:$fanInfo){Button("OK"){}}
            message:{Text("Velg Auto, Cool eller Max i menyen. Cool starter på minst 40 % og øker med varmebelastningen. Manuell styring varer i opptil 15 minutter og krever en støttet Mac. Bruk bare én viftestyringsapp om gangen.")}
    }
}
