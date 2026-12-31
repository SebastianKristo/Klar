import SwiftUI

enum ProtectedPaths {
    static var paths:[String] {UserDefaults.standard.stringArray(forKey:"protectedPaths") ?? []}
    static func covers(_ path:String,paths:[String])->Bool {
        let p=path.lowercased().precomposedStringWithCanonicalMapping
        return paths.contains {
            let q=$0.lowercased().precomposedStringWithCanonicalMapping
            return q=="/" || p==q || p.hasPrefix(q+"/") || q.hasPrefix(p+"/")
        }
    }
}
struct ExclusionList:View {
    @State var paths=ProtectedPaths.paths
    @State var show=false
    var body:some View {
        Button("Beskyttede stier (\(paths.count))"){show=true}
        .sheet(isPresented:$show){
            VStack(alignment:.leading,spacing:14){
                Text("Beskytt mot opprydding").font(.title2.bold())
                Text("Valgte stier, innholdet og overordnede mapper beskyttes mot flytting i Klar. Skann på nytt for å oppdatere listen over treff.")
                List(paths,id:\.self){p in
                    HStack{Text(p).lineLimit(2).truncationMode(.middle);Spacer()
                        Button("Fjern beskyttelse"){paths.removeAll{$0==p};save()}
                    }
                }
                HStack{
                    Button("Legg til …"){
                        let p=NSOpenPanel();p.canChooseDirectories=true;p.canChooseFiles=true;p.allowsMultipleSelection=true
                        if p.runModal() == .OK {
                            paths=Set(paths+p.urls.map{$0.resolvingSymlinksInPath().standardizedFileURL.path}).sorted()
                            save()
                        }
                    }
                    Spacer()
                    Button("Ferdig"){show=false}.keyboardShortcut(.defaultAction)
                }
            }.padding(22).frame(width:600,height:390)
        }
    }
    func save(){UserDefaults.standard.set(paths,forKey:"protectedPaths")}
}
func inspectProject(_ url:URL)->KlarProject? {
    var info=KlarProject()
    let valid=url.withUnsafeFileSystemRepresentation{klar_project($0,&info,{Task.isCancelled})}
    return valid ? info:nil
}
extension Scanner {
    func projects(_ root:URL) {
        let blocked=[".git",".svn",".hg",".venv","vendor","Pods",".cache"]
        guard let en=fm.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[.skipsPackageDescendants],errorHandler:{_,_ in self.skipped+=1;return true}) else{skipped+=1;return}
        for case let u as URL in en {
            if Task.isCancelled {return}
            guard let v=try? u.resourceValues(forKeys:keys),v.isDirectory==true,v.isSymbolicLink != true else{continue}
            let name=u.lastPathComponent
            if v.isUbiquitousItem==true || blocked.contains(name) || u.path.contains("/Library/CloudStorage/") || u.path.contains("/Library/Mobile Documents/") {en.skipDescendants();continue}
            report(u)
            guard klar_candidate(name) else{
                if name.hasPrefix(".") {en.skipDescendants()}
                continue
            }
            en.skipDescendants()
            let project=u.deletingLastPathComponent()
            guard var info=inspectProject(u) else {skipped+=1;continue}
            let marker=withUnsafeBytes(of:&info.marker){String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}
            let days=max(0,Int((Date().timeIntervalSince1970-Double(info.newest))/86400))
            rows.append(Entry(u,"Prosjektfiler",info.size,"\(project.lastPathComponent) · \(marker) · endret for \(days) dager siden",true,projectStamp:info.stamp))
        }
        rows.sort{$0.size>$1.size}
    }
}
struct ProjectPicker:View {
    @ObservedObject var m:Model
    var body:some View {
        HStack(spacing:15){
            Image(systemName:"shippingbox.fill").font(.title).foregroundStyle(.mint)
            VStack(alignment:.leading,spacing:4){
                Text("Byggemapper og avhengigheter").font(.headline)
                Text("Finn blant annet node_modules, .build og target i en valgt prosjektmappe.").font(.callout).opacity(0.72)
            }
            Spacer()
            Button("Velg mappe …"){
                let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true
                guard p.runModal() == .OK,let root=p.url else{return}
                m.reset(.files);m.folder=root;m.scan("Prosjektfiler")
            }
        }.padding(16).background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:14))
    }
}
