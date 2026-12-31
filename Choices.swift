import SwiftUI

struct ScanOptions:View {
    @ObservedObject var m:Model
    @State private var showing=false
    var body:some View {
        Button{showing.toggle()}label:{
            Label(m.modules.count==5 ? "Tilpass skanning":"\(m.modules.count) av 5 moduler",systemImage:"slider.horizontal.3")
        }.controlSize(.large).popover(isPresented:$showing){
            VStack(alignment:.leading,spacing:14){
                Text("Smart pleie").font(.title3.bold())
                ForEach(parts){a in
                    Toggle(isOn:Binding(get:{m.modules.contains(a)},set:{on in
                        if on {m.modules.insert(a)}
                        else if m.modules.count>1 {m.modules.remove(a)}
                        UserDefaults.standard.set(m.modules.map(\.id),forKey:"smartModules")
                    })){
                        HStack{Medal(a:a);Text(a.title)}
                    }.disabled(m.modules.count==1 && m.modules.contains(a))
                }
                HStack{
                    Button("Velg alle"){m.modules=Set(parts);UserDefaults.standard.removeObject(forKey:"smartModules")}
                    Spacer()
                    Button("Ferdig"){showing=false}.keyboardShortcut(.defaultAction)
                }
            }.padding(18).frame(width:270)
        }
    }
}
struct RelatedItems:View {
    @ObservedObject var m:Model
    let app:Entry
    @State var showing=false
    var files:[Entry]{m.rows.filter{$0.owner==app.url}}
    func preset(removeApp:Bool){
        m.selected.subtract(([app]+files).map(\.url))
        m.selected.formUnion(files.filter{$0.allowed && $0.group=="Tilknyttede filer"}.map(\.url))
        if removeApp && app.allowed {m.selected.insert(app.url)}
        FX.play("select")
    }
    var body:some View {
        Button("Appfiler"){showing=true}.sheet(isPresented:$showing){
            VStack(alignment:.leading,spacing:15){
                HStack{
                    Image(nsImage:NSWorkspace.shared.icon(forFile:app.url.path)).resizable().frame(width:50,height:50)
                    VStack(alignment:.leading){Text(app.name).font(.title2.bold());Text(app.detail).foregroundStyle(.secondary)}
                }
                Text("Velg appen og filene du vil gjennomgå. Innstillinger kan gå tapt. Lukk appen før du fortsetter.").fixedSize(horizontal:false,vertical:true)
                List([app]+files){e in
                    HStack{
                        Toggle("",isOn:Binding(get:{m.selected.contains(e.url)},set:{value in
                            if value {m.selected.insert(e.url)} else {m.selected.remove(e.url)}
                        })).labelsHidden().disabled(!e.allowed)
                        Text(e.url.path).lineLimit(2).truncationMode(.middle)
                        Spacer();Text(bytes(e.size))
                        Button{reveal(e.url)}label:{Image(systemName:"magnifyingglass")}
                    }
                }
                if files.isEmpty {Text("Ingen tilknyttede filer funnet i de undersøkte mappene.").foregroundStyle(.secondary)}
                Text("Lokale appdata kan inneholde dokumenter og må velges enkeltvis. Valgene flyttes først etter gjennomgang.").font(.caption).foregroundStyle(.secondary)
                HStack{
                    Button("Velg for avinstallering"){preset(removeApp:true)}.disabled(!app.allowed)
                    Button("Velg for nullstilling"){preset(removeApp:false)}.disabled(!files.contains{$0.allowed && $0.group=="Tilknyttede filer"})
                    Button("Velg innstillinger"){m.selected.formUnion(files.filter{$0.allowed && $0.url.pathExtension=="plist"}.map(\.url))}.disabled(!files.contains{$0.allowed && $0.url.pathExtension=="plist"})
                    Spacer();Button("Ferdig"){showing=false}.keyboardShortcut(.defaultAction)}
            }.padding(22).frame(width:715,height:475)
        }
    }
}
