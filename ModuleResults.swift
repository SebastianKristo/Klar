import SwiftUI

struct ModuleSky:View {
    let area:Area
    var palette:[Color] {
        switch area {
        case .files:return [Color(0x005e65),Color(0x008e85),Color(0x00433d),Color(0x007781)]
        case .clean:return [Color(0x063810),Color(0x4c7c0a),Color(0x00260e),Color(0x076821)]
        case .speed:return [Color(0x741900),Color(0xbb3100),Color(0x841c01),Color(0xc25b00)]
        case .guarding:return [Color(0x560027),Color(0xa00089),Color(0x650032),Color(0xb32a94)]
        case .cloud:return [Color(0x337eb7),Color(0x458cce),Color(0x0e2557),Color(0x235598)]
        case .apps:return [Color(0x002458),Color(0x502198),Color(0x071953),Color(0x104eba)]
        default:return [Color(0x130b30),Color(0x40097e),Color(0x15082e),Color(0x52129f)]
        }
    }
    var body:some View {
        let p=palette
        LinearGradient(colors:[p[0],p[2]],startPoint:.topLeading,endPoint:.bottomTrailing)
            .overlay(RadialGradient(colors:[p[1],.clear],center:area == .cloud ? UnitPoint(x:0.39,y:0.45):UnitPoint(x:0.82,y:area == .lens ? 0.79:0.21),startRadius:10,endRadius:650))
            .overlay(RadialGradient(colors:[p[3],.clear],center:UnitPoint(x:area == .guarding ? 0.52:0.22,y:0.98),startRadius:0,endRadius:635))
    }
}
extension View {
    func frost(_ radius:CGFloat=16)->some View {
        background(LinearGradient(colors:[.white.opacity(0.23),.white.opacity(0.115)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:radius))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(.white.opacity(0.14)))
    }
}
struct FrostButton:ButtonStyle {
    var primary=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:13,weight:.medium)).padding(.horizontal,12).frame(height:31)
            .foregroundStyle(primary ? Color.black:Color.white)
            .background(.white.opacity(primary ? 0.92:0.1),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(.white.opacity(0.2)))
            .opacity(configuration.isPressed ? 0.65:1)
    }
}
struct HighlightTile:View {
    let title:String, note:String, symbol:String, tint:Color
    var tall=false
    var action:String?=nil
    var perform:(()->Void)?=nil
    let review:()->Void
    @State private var hover=false
    @Environment(\.accessibilityReduceMotion) private var reduce
    func art(_ icon:String,_ size:CGFloat)->some View {
        Image(systemName:icon).font(.system(size:size,weight:.medium)).foregroundStyle(.linearGradient(colors:[.white,tint,tint.opacity(0.66)],startPoint:.top,endPoint:.bottom)).shadow(color:.black.opacity(0.24),radius:3,y:4)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            HStack(alignment:.top){
                VStack(alignment:.leading,spacing:6){
                    Text(title).font(.system(size:18,weight:.semibold)).lineLimit(2)
                    if !note.isEmpty {Text(note).font(.system(size:15)).opacity(0.77).lineLimit(tall ? 4:3)}
                }.minimumScaleFactor(0.82)
                Spacer(minLength:0)
                if !tall {art(symbol,34)}
            }
            Spacer(minLength:0)
            if tall {
                HStack(spacing:20){
                    art("clock.badge.checkmark.fill",32)
                    art(symbol,68)
                    art("folder.fill.badge.gearshape",32)
                }.frame(maxWidth:.infinity).scaleEffect(hover && !reduce ? 1.045:1)
                Spacer(minLength:0)
            }
            HStack{
                Spacer()
                Button("Se gjennom",action:review).buttonStyle(FrostButton())
                if let action,let perform {Button(action,action:perform).buttonStyle(FrostButton(primary:true))}
            }
        }.padding(18).frame(maxWidth:.infinity,maxHeight:.infinity).frost()
        .background(.white.opacity(hover ? 0.045:0),in:RoundedRectangle(cornerRadius:16))
        .onHover{hover=$0}.animation(reduce ? nil:.easeOut(duration:0.18),value:hover)
    }
}
struct Highlights:View {
    @ObservedObject var m:Model
    var a:Area {m.area}
    func group(_ key:String)->[Entry]{m.rows.filter{$0.group==key}}
    func amount(_ key:String)->String {bytes(group(key).reduce(Int64(0)){$0+$1.size})}
    func show(_ key:String=""){m.query="";m.filter=key;m.detail=a}
    func clean(_ key:String){
        let eligible=group(key).filter { entry in
            guard entry.allowed else{return false}
            return entry.url.path.utf8CString.withUnsafeBytes { buffer in
                !klar_review_only(buffer.bindMemory(to:UInt8.self).baseAddress,buffer.count-1)
            }
        }
        m.selected=Set(eligible.map(\.url))
        if m.selected.isEmpty {show(key)} else {m.reviewing=true}
    }
    var heading:String {
        switch a {
        case .clean:return "Klar fant "+bytes(m.rows.filter(\.allowed).reduce(Int64(0)){$0+$1.size})+" som kan ryddes opp."
        case .guarding:return (m.antivirus.isEmpty ? "Virussøk ble ikke kjørt.":m.antivirus)+"\nSe gjennom signaturer og personvern."
        case .speed:return "Se anbefalt vedlikehold eller\ngå gjennom aktive prosesser selv."
        default:return "Du har \(Set(m.rows.map(\.url)).count) filer å gå gjennom.\nVelg en kategori eller se alle filene."
        }
    }
    func tile(_ title:String,_ note:String,_ icon:String,_ key:String,tall:Bool=false,action:String?=nil,perform:(()->Void)?=nil,review:(()->Void)?=nil)->some View {
        HighlightTile(title:title,note:note,symbol:icon,tint:a.tint,tall:tall,action:action,perform:perform,review:review ?? {show(key)})
    }
    @ViewBuilder var lead:some View {
        switch a {
        case .clean:tile(amount("Hurtigbuffer")+" hurtigbuffer","Midlertidige filer fra systemet og appene dine.","clock.fill","Hurtigbuffer",tall:true,action:group("Hurtigbuffer").isEmpty ? nil:"Rydd opp",perform:{clean("Hurtigbuffer")})
        case .speed:tile("Vedlikehold","Velg oppgaver i Mine verktøy, eller se hvilke prosesser som bruker mest minne.","gearshape.2.fill","Prosesser",tall:true,action:"Verktøy",perform:{m.reset(.tools)})
        case .guarding:tile(m.antivirus.isEmpty ? "Virussøk av":"\(group("ClamAV-funn").count) ClamAV-funn","\(group("Må undersøkes").count) appsignaturer bør undersøkes.","ladybug.fill",group("ClamAV-funn").isEmpty ? "Må undersøkes":"ClamAV-funn",tall:true,action:"Virussøk",perform:{m.reset(.tools)})
        default:tile("\(group("Duplikater").count) duplikater","Gå gjennom "+amount("Duplikater")+" med kopier før du rydder opp.","photo.stack.fill","Duplikater",tall:true)
        }
    }
    @ViewBuilder var upper:some View {
        switch a {
        case .clean:tile(amount("Papirkurv")+" i papirkurven","Kontroller innholdet før du tømmer den i Finder.","trash.fill","Papirkurv",action:"Åpne",perform:{NSWorkspace.shared.open(home.appendingPathComponent(".Trash"))})
        case .speed:tile("\(group("Brukeragenter").count) brukeragenter","Se hva som kan starte når du logger inn.","person.crop.circle.fill","Brukeragenter",action:"Innstillinger",perform:{openLink("x-apple.systempreferences:com.apple.LoginItems-Settings.extension")})
        case .guarding:tile("\(group("Tilgangsforespørsler").count) apper ber om tilgang","Se erklærte behov for blant annet kamera og mikrofon. Kontroller tillatelser i Systeminnstillinger.","video.fill","Tilgangsforespørsler")
        default:tile("\(group("Lignende bilder").count) lignende bilder","Sammenlign bildene før du velger hvilke du vil beholde.","photo.on.rectangle.angled","Lignende bilder")
        }
    }
    var downloads:[String] {
        let sums=Dictionary(grouping:m.rows.filter{$0.group.hasPrefix("Lastet ned med ")},by:\.group).mapValues{$0.reduce(Int64(0)){$0+$1.size}}
        return sums.keys.sorted{(sums[$0] ?? 0)>(sums[$1] ?? 0)}
    }
    @ViewBuilder var lower:some View {
        switch a {
        case .clean:
            if group("Universelle apper").isEmpty {tile(amount("Utviklerbuffer")+" utviklerbuffer","Byggefiler som Xcode kan opprette på nytt.","hammer.fill","Utviklerbuffer")}
            else {tile("\(group("Universelle apper").count) universelle apper","Hovedfilene har kode for flere arkitekturer. Klar viser størrelsen uten å endre signerte apper.","circle.lefthalf.filled","Universelle apper")}
        case .speed:tile("\(group("Bakgrunnstjenester").count) bakgrunnstjenester","Se tjenester som kan kjøre i bakgrunnen på Macen.","bolt.fill","Bakgrunnstjenester")
        case .guarding:
            HStack(spacing:15){
                tile("Nettleserbuffer","Skann lokale nettleserprofiler.","globe","",review:{m.reset(.clean);m.scan("Nettleserbuffer")})
                tile("\(group("Må undersøkes").count) signaturavvik","","doc.text.fill","Må undersøkes")
            }
        default:
            HStack(spacing:15){
                let categories=Array((downloads+["Store filer","Gamle filer"]).prefix(2))
                ForEach(categories,id:\.self){key in
                    tile(amount(key)+" "+key.prefix(1).lowercased()+String(key.dropFirst()),"",key.hasPrefix("Lastet") ? "arrow.down.circle.fill":key=="Store filer" ? "archivebox.fill":"clock.fill",key)
                }
            }
        }
    }
    var body:some View {
        GeometryReader{g in
            VStack(spacing:0){
                VStack(spacing:17){
                    Text(heading).font(.system(size:22,weight:.semibold)).multilineTextAlignment(.center).lineLimit(3)
                    Button(a == .files ? "Se alle filer":a == .speed ? "Vis alle oppgaver":"Se alle treff"){show()}.buttonStyle(FrostButton()).scaleEffect(1.12)
                    if m.skipped>0 {Text("\(m.skipped) oppføringer kunne ikke leses.").font(.caption)}
                }.frame(maxWidth:.infinity,maxHeight:.infinity).offset(y:-12)
                HStack(spacing:15){
                    lead.frame(width:(g.size.width-30)/3)
                    VStack(spacing:15){upper;lower}
                }.frame(height:g.size.height*0.64)
            }.frame(width:g.size.width,height:g.size.height)
        }.padding(.horizontal,29).padding(.bottom,29)
    }
}
