import SwiftUI
struct WindowSetup:NSViewRepresentable {
    func makeNSView(context:Context)->NSView {
        let v=NSView()
        DispatchQueue.main.async {
            guard let w=v.window else{return}
            StatusIcon.current?.register(w)
            w.isOpaque=true;w.backgroundColor = NSColor(calibratedRed:0.04,green:0.02,blue:0.17,alpha:1);w.isMovableByWindowBackground=true
        }
        return v
    }
    func updateNSView(_ v:NSView,context:Context){}
}
let parts:[Area]=[.clean,.guarding,.speed,.apps,.files]
extension Area {
    var categories:[String] {
        switch self {
        case .clean:return ["Verktøybuffer","Hurtigbuffer","Logger","Nettleserbuffer","E-postvedlegg","Papirkurv","iOS-kopier","Utviklerbuffer"]
        case .guarding:return ["ClamAV-funn","Må undersøkes","Gyldig signatur","Tidligere kontrollert","Tilgangsforespørsler"]
        case .speed:return ["Kontroller oppstart","Prosesser","Brukeragenter","Bakgrunnstjenester"]
        case .apps:return ["Installasjonsfiler","Mulige rester","Lokale appdata","Installerte apper","Tilknyttede filer"]
        case .files:return ["Duplikater","Lignende bilder","Andre filer","Gamle filer","Store filer","Lokale KI-modeller"]
        default:return []
        }
    }
}
struct Overview:View {
    @State private var opened=false
    var stacked:Bool {!opened && !reduce && !m.done && !CommandLine.arguments[0].hasSuffix("/check")}
    @ObservedObject var m:Model
    @Environment(\.accessibilityReduceMotion) var reduce
    var body:some View {
        VStack(spacing:14){
            Text(m.done ? (m.selected.isEmpty ? "Skanningen er ferdig. Se hva vi fant.":"\(m.selected.count) valgt • "+bytes(m.picked.reduce(0){$0+$1.size})):"Skanner Macen …").font(.system(size:27,weight:.regular)).padding(.vertical,10)
            GeometryReader{proxy in
                let size=proxy.size
                ZStack(alignment:.topLeading) {
                    ForEach(parts){a in
                        let box=rect(a,size)
                        SummaryTile(m:m,a:a)
                            .frame(width:box.width,height:box.height)
                            .rotation3DEffect(.degrees(stacked ? -43:0),axis:(x:0.06,y:1,z:0.05),perspective:0.53)
                            .position(x:box.midX,y:box.midY)
                            .animation(reduce || m.done ? nil:.spring(duration:0.72,bounce:0.09).delay(Double(a.id-1)*0.044),value:stacked)
                            .zIndex(Double(6-a.id))
                    }
                    if let stage=m.stage,parts.contains(stage) {
                        let box=rect(stage,size)
                        Pearl().modifier(Flight(x:box.midX+min(119,box.width*0.33),y:box.midY+16,phase:reduce ? 0:CGFloat(stage.id))).zIndex(8)
                    }
                }.frame(width:size.width,height:size.height)
                .animation(reduce ? nil:.spring(duration:0.58,bounce:0.12),value:m.stage)
                .onAppear{
                    if !opened {withAnimation(reduce ? nil:.spring(duration:0.94,bounce:0.06).delay(0.16)){opened=true}}
                }
            }
            if m.skipped>0 && m.done {Text("\(m.skipped) oppføringer kunne ikke leses").font(.caption)}
        }.padding(.horizontal,28).padding(.bottom,124)
    }
    func rect(_ a:Area,_ size:CGSize)->CGRect {
        let w=size.width,h=size.height
        if stacked {
            let i=CGFloat(a.id-1)
            return CGRect(x:w*(0.035+i*0.152),y:h*(0.175-i*0.031),width:w*0.338,height:h*0.71)
        }
        let first=a.id<=3
        let top=(h-14)*(m.stage == .apps || m.stage == .files ? 0.32:m.stage != nil ? 0.66:0.5)
        let row=first ? [Area.clean,.guarding,.speed]:[Area.apps,.files]
        let active=row.contains(m.stage ?? .smart)
        let inset:CGFloat=m.done ? 0:(active ? 0:first ? w*0.025:w*0.133)
        let remaining=w-14*CGFloat(row.count-1)-2*inset
        var x:CGFloat=inset
        for entry in row {
            let portion:CGFloat=active ? (m.stage==entry ? 0.504:0.496/CGFloat(row.count-1)):1/CGFloat(row.count)
            let width=remaining*portion
            if entry==a {return CGRect(x:x,y:first ? 0:top+14,width:width,height:first ? top:h-top-14)}
            x+=width+14
        }
        return .zero
    }
}
struct SummaryTile:View {
    @ObservedObject var m:Model
    let a:Area
    var active:Bool {m.stage==a}
    @State var hot=false
    @Environment(\.accessibilityReduceMotion) var reduce
    var list:[Entry] {m.rows.filter{a.categories.contains($0.group)}}
    var title:String {
        switch a {
        case .clean:return bytes(list.filter(\.allowed).reduce(0){$0+$1.size})
        case .guarding:
            let count=list.filter{$0.group=="ClamAV-funn"}.count
            if count>0 {return "\(count) ClamAV-funn"}
            if m.antivirus.contains("ufullstendig") {return "Sjekk virussøk"}
            return "\(list.filter{$0.group=="Må undersøkes"}.count) avvik"
        case .speed:return "\(list.filter{$0.group=="Prosesser"}.count) prosesser"
        case .apps:return list.count==1 ? "1 installasjonsfil":"\(list.count) installasjonsfiler"
        default:return list.count==1 ? "1 duplikat":"\(list.count) duplikater"
        }
    }
    var body:some View {
        ZStack(alignment:.topTrailing){
            RoundedRectangle(cornerRadius:17).fill(LinearGradient(colors:[.white.opacity(0.16),.white.opacity(0.036)],startPoint:.topLeading,endPoint:.bottomTrailing))
            RadialGradient(colors:[a.tint.opacity(active ? 0.68:0.52),.clear],center:active ? .bottom:.topTrailing,startRadius:0,endRadius:active ? 390:218)
            if active {
                VStack{
                    Text(m.current.hasPrefix("ClamAV") && a == .guarding ? "Søker etter skadevare …" : ["","Leter etter bufferfiler …","Kontrollerer signaturer …","Leser prosesser …","Finner installasjonsfiler …","Sammenligner filer …"][a.id]).font(.title2)
                    Hero(a:a).overlay{ScanSweep()}.scaleEffect(0.53).frame(width:170,height:166)
                    Text(m.current).font(.caption).lineLimit(1).truncationMode(.middle).opacity(0.75)
                }.padding().frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                Glass(a:a).scaleEffect(m.done ? 0.56:0.45).frame(width:150,height:130).offset(x:37,y: -18)
                VStack(alignment:.leading,spacing:9){
                    HStack(spacing:7){
                        if m.done && list.contains(where:{$0.bulkEligible}){
                            let urls=Set(list.filter(\.bulkEligible).map(\.url))
                            Button{
                                if urls.isSubset(of:m.selected) {m.selected.subtract(urls)} else {m.selected.formUnion(urls)}
                            }label:{Image(systemName:urls.isSubset(of:m.selected) ? "checkmark.square.fill":"square").font(.title3)}
                                .buttonStyle(.plain).help("Velg eller fjern anbefalte treff i "+a.title)
                        }
                        Text(a.title).fontWeight(.semibold).opacity(0.88)
                    }
                    Spacer()
                    if !m.modules.contains(a){Text("Hoppet over").opacity(0.65)}
                    else if m.done || (m.stage?.id ?? 0)>a.id {
                        Text(title).contentTransition(.numericText()).font(.system(size:27,weight:.semibold)).tracking(-0.6).minimumScaleFactor(0.62).lineLimit(1)
                        HStack {
                            Text(["","til vurdering","i signaturkontrollen","over 10 MB","i Nedlastinger","i Nedlastinger"][a.id]).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                            Spacer()
                            if m.done {Button("Vis"){m.detail=a;m.filter="";m.query=""}}
                        }
                    } else {Text("Venter").opacity(0.6)}
                }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity).clipShape(RoundedRectangle(cornerRadius:17))
        .overlay(RoundedRectangle(cornerRadius:17).stroke(.linearGradient(colors:[.white.opacity(hot ? 0.68:0.32),.white.opacity(0.07),.white.opacity(active ? 0.38:0.16)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1))
        .shadow(color:a.tint.opacity(hot ? 0.36:0),radius:15,y:5)
        .rotation3DEffect(.degrees(hot && !reduce ? -3:0),axis:(x:0.65,y:0.3,z:0),perspective:0.44)
        .scaleEffect(hot && !reduce ? 1.012:1)
        .onHover{inside in withAnimation(.easeOut(duration:0.16)){hot=inside && m.done}}
        
    }
}
struct Landing:View {
    @AppStorage("checkFiles") var check=false
    @ObservedObject var m:Model
    var a:Area {m.area}
    func featureIcon(_ index:Int)->String {
        let rows=[["clock.fill","gearshape.fill","checkmark.shield.fill"],["trash.fill","paperclip","globe"],["signature","hand.raised.fill","shield.fill"],["cpu","gearshape.2.fill","person.fill"],["trash.fill","folder.fill","shippingbox.fill"],["doc.on.doc.fill","photo.fill","clock.fill"],["folder.fill","circle.grid.3x3.fill","externaldrive.fill"],["icloud.fill","folder.fill","arrow.down.circle.fill"]]
        guard rows.indices.contains(a.id) else{return "circle"}
        return rows[a.id][index]
    }
    var body:some View {
        GeometryReader{g in
            HStack(spacing:28) {
                Hero(a:a).scaleEffect(min(1,g.size.width/835)).frame(width:g.size.width*0.41)
                VStack(alignment:.leading,spacing:0){
                    Text(a.title).font(.system(size:39,weight:.light)).padding(.bottom,11)
                    Text(a.intro).font(.system(size:16)).foregroundStyle(.white.opacity(0.75)).fixedSize(horizontal:false,vertical:true).padding(.bottom,28)
                    if a != .cloud {ForEach(a.features.indices,id:\.self){i in
                        HStack(spacing:15){
                            Image(systemName:featureIcon(i))
                                .font(.system(size:15)).frame(width:25,height:25).background(a.tint.opacity(0.4).gradient,in:RoundedRectangle(cornerRadius:7))
                            Text(a.features[i]).font(.system(size:14,weight:.medium))
                        }.frame(height:46)}
                    }
                    if a == .smart {ScanOptions(m:m).padding(.top,14)}
                    if a == .guarding {
                        VaultButton()
                        Toggle("Virussøk i Nedlastinger",isOn:$check).toggleStyle(.switch).padding(.top,12).disabled(!Shield.available)
                    }
                    if a == .cloud {CloudRoots(m:m)}
                    if [.files,.lens].contains(a){
                        Button{m.choose()}label:{Label(a == .files && !m.more.isEmpty ? String(m.more.count+1)+" mapper":(a == .files ? m.folder:m.lens).lastPathComponent+"   ⌄",systemImage:"folder")}.controlSize(.large).padding(.top,14)
                    }
                }.frame(maxWidth:a == .cloud ? 390:326,alignment:.leading)
            }.frame(width:g.size.width,height:g.size.height-98)
        }
    }
}
