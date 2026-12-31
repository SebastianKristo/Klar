import SwiftUI
import QuickLook

struct LensExplorer:View {
    @ObservedObject var m:Model
    @State private var preview:URL?
    @State private var hovered:String?
    @State private var disk=""
    @State private var capacity:Int64=0
    @State private var available:Int64=0
    var items:[Entry]{m.visible}
    func toggle(_ e:Entry){
        guard e.allowed else{return}
        if !m.selected.insert(e.url).inserted {m.selected.remove(e.url)}
    }
    func open(_ e:Entry){
        if e.url.hasDirectoryPath {m.navigate(e.url)} else {preview=e.url}
    }
    var volume:some View {
        VStack(spacing:9){
            HStack{
                Text(disk).bold().lineLimit(1)
                Spacer()
                if capacity>0 {Text(bytes(capacity-available)+" av "+bytes(capacity)+" brukt").font(.caption)}
            }
            GeometryReader {g in
                let used=max(0,capacity-available)
                let portion=min(used,m.picked.reduce(Int64(0)){$0+$1.size})
                HStack(spacing:0){
                    Rectangle().fill(.white.opacity(0.86)).frame(width:g.size.width*CGFloat(used-portion)/CGFloat(max(capacity,1)))
                    Rectangle().fill(.pink).frame(width:g.size.width*CGFloat(portion)/CGFloat(max(capacity,1)))
                }.frame(width:g.size.width,alignment:.leading).background(.black.opacity(0.25)).clipShape(Capsule())
            }.frame(height:6)
        }.padding(18).frost().onAppear{
            let info=try? m.lens.resourceValues(forKeys:[.volumeNameKey,.volumeTotalCapacityKey,.volumeAvailableCapacityKey])
            disk=info?.volumeName ?? "Disk"
            capacity=Int64(info?.volumeTotalCapacity ?? 0);available=Int64(info?.volumeAvailableCapacity ?? 0)
        }
    }
    func row(_ e:Entry)->some View {
        HStack(spacing:10){
            Button{toggle(e)}label:{
                Image(systemName:m.selected.contains(e.url) ? "checkmark.square.fill":e.allowed ? "square":"chevron.right").font(.system(size:15)).opacity(e.allowed ? 1:0.6)
            }.disabled(!e.allowed).accessibilityLabel("Velg "+e.name)
            Button{open(e)}label:{
                HStack(spacing:12){
                    Image(nsImage:NSWorkspace.shared.icon(forFile:e.url.path)).resizable().frame(width:29,height:29)
                    Text(e.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(bytes(e.size)).font(.caption).opacity(0.8)
                }.contentShape(Rectangle())
            }
        }.buttonStyle(.plain).padding(.horizontal,11).frame(height:41)
        .background(.white.opacity(hovered==e.id ? 0.24:m.selected.contains(e.url) ? 0.09:0),in:RoundedRectangle(cornerRadius:9))
        .onHover{hovered=$0 ? e.id:nil}.contextMenu{Button("Vis i Finder"){reveal(e.url)}}
    }
    var files:some View {
        VStack(alignment:.leading,spacing:9){
            HStack{
                Image(nsImage:NSWorkspace.shared.icon(forFile:m.lens.path)).resizable().frame(width:39,height:39)
                VStack(alignment:.leading,spacing:4){
                    Text(m.lens.lastPathComponent).font(.headline).lineLimit(1)
                    Text(bytes(m.rows.reduce(Int64(0)){$0+$1.size})+"   |   \(m.rows.count) elementer").font(.caption).opacity(0.8)
                }
                Spacer()
                Button{m.choose()}label:{Image(systemName:"folder.badge.plus")}.buttonStyle(.plain).help("Velg mappe")
            }.padding(10)
            HStack{
                Button(m.selected.isEmpty ? "Velg alle filer":"Fjern valg"){
                    m.selected=m.selected.isEmpty ? Set(items.filter(\.allowed).map(\.url)):[]
                }.buttonStyle(.plain)
                Group {
                    if CommandLine.arguments[0].hasSuffix("/check") {Text("Søk").opacity(0.6).frame(maxWidth:.infinity,alignment:.leading)}
                    else {TextField("Søk",text:$m.query).textFieldStyle(.plain)}
                }.padding(6).background(.white.opacity(0.1),in:RoundedRectangle(cornerRadius:7))
            }.padding(.horizontal,10)
            if m.skipped>0 {Text("\(m.skipped) hoppet over").foregroundStyle(.yellow)}
            if CommandLine.arguments[0].hasSuffix("/check"){
                ForEach(items.prefix(8)){row($0)}
                Spacer()
            } else {
                ScrollView{LazyVStack(spacing:2){ForEach(items){row($0)}}}
            }
        }.padding(9).frost()
    }
    var trail:some View {
        HStack(spacing:7){
            Button{m.step(false)}label:{Image(systemName:"chevron.left")}.disabled(m.past.isEmpty)
            Button{m.step(true)}label:{Image(systemName:"chevron.right")}.disabled(m.future.isEmpty)
            let parts=m.lens.pathComponents
            ForEach(parts.indices.suffix(5),id:\.self){i in
                let url=URL(fileURLWithPath:NSString.path(withComponents:Array(parts.prefix(i+1))),isDirectory:true)
                Button{m.navigate(url)}label:{
                    Label(i==0 ? disk:parts[i],systemImage:i==0 ? "internaldrive":"folder.fill").lineLimit(1).truncationMode(.middle)
                }.buttonStyle(.plain).help(url.path)
                if i<parts.count-1 {Image(systemName:"chevron.right").font(.caption2).opacity(0.6)}
            }
            Spacer()
            Button{m.scan()}label:{Image(systemName:"arrow.clockwise")}
        }
    }
    var body:some View {
        GeometryReader{g in
            HStack(spacing:14){
                VStack(spacing:9){volume;files}.frame(width:g.size.width*0.355)
                VStack{
                    trail
                    if items.isEmpty {ContentUnavailableView("Ingen treff",systemImage:"folder")}
                    else {StorageBubbles(list:items,selected:m.selected){e in
                        if e.allowed {toggle(e)} else {open(e)}
                    }}
                    HStack{
                        Spacer()
                        Text("\(m.selected.count) valgt    |    "+bytes(m.picked.reduce(Int64(0)){$0+$1.size}))
                        Spacer()
                        Button("Gå gjennom og fjern"){m.reviewing=true}.buttonStyle(.borderedProminent).tint(Color(0xd000a9)).controlSize(.large).disabled(m.selected.isEmpty)
                    }
                }
            }.frame(width:g.size.width,height:g.size.height)
        }.padding(.horizontal,17).padding(.top,7).padding(.bottom,16).quickLookPreview($preview)
    }
}
