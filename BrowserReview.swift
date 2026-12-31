import SwiftUI

struct BrowserReview:View {
    @ObservedObject var m:Model
    @State private var showing=false
    static let apps=[
        ("Safari","com.apple.Safari","Innstillinger → Personvern → Administrer nettstedsdata"),
        ("Chrome","com.google.Chrome","Innstillinger → Personvern og sikkerhet → Slett nettleserdata"),
        ("Edge","com.microsoft.edgemac","Innstillinger → Personvern, søk og tjenester → Fjern nettleserdata"),
        ("Firefox","org.mozilla.firefox","Innstillinger → Personvern og sikkerhet → Infokapsler og nettstedsdata"),
        ("Brave","com.brave.Browser","Innstillinger → Personvern og sikkerhet → Slett nettleserdata")]
    var body:some View {
        Button("Nettlesere"){showing=true}.sheet(isPresented:$showing){
            VStack(alignment:.leading,spacing:15){
                Label("Nettlesere",systemImage:"globe").font(.title.bold())
                Text("Lukk nettleserne før du rydder i bufferen. Bruk nettleserens egne valg for historikk og informasjonskapsler. Disse kan være synkronisert med andre enheter.").fixedSize(horizontal:false,vertical:true)
                ForEach(Self.apps,id:\.1){name,id,hint in
                    if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) {
                        HStack {
                            Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:34,height:34)
                            VStack(alignment:.leading){Text(name).bold();Text(hint).font(.caption).foregroundStyle(.secondary)}
                            Spacer()
                            Button("Åpne"){NSWorkspace.shared.open(url)}
                        }
                    }
                }
                HStack{
                    Button("Lukk"){showing=false}
                    Spacer()
                    Button("Søk etter buffer"){showing=false;m.reset(.clean);m.scan("Nettleserbuffer")}.buttonStyle(.borderedProminent)
                }
            }.padding(24).frame(width:580)
        }
    }
}
extension Scanner {
    func profileCaches(){
        for (name,bid,_) in BrowserReview.apps {
            guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bid) else {continue}
            var paths=[String]()
            switch name {
            case "Safari":paths=["Containers/com.apple.Safari/Data/Library/Caches/com.apple.Safari","Caches/com.apple.Safari","Caches/com.apple.Safari.WebKitCache"]
            case "Chrome":paths=["Caches/Google/Chrome","Caches/com.google.Chrome"]
            case "Brave":paths=["Caches/BraveSoftware/Brave-Browser"]
            case "Edge":paths=["Caches/Microsoft Edge","Caches/com.microsoft.edgemac"]
            default:paths=["Caches/Firefox/Profiles","Caches/org.mozilla.firefox"]
            }
            for rel in paths {
                let base=home.appendingPathComponent("Library/"+rel)
                for cache in list(base) {
                    if Task.isCancelled{return}
                    rows.append(Entry(cache,"Nettleserbuffer",size(cache),name+" • "+rel,true,owner:app))
                }
            }
        }
        browserData()
    }
}
