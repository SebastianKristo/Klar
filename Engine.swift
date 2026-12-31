import AppKit
import CryptoKit
import Security
import ImageIO
let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
func bytes(_ n:Int64)->String { n==0 ? "0 KB" : ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
enum Area:Int, CaseIterable, Identifiable {
    case smart,clean,guarding,speed,apps,files,lens,cloud,tools,history
    var id:Int {rawValue}
    var title:String {["Smart pleie","Opprydding","Beskyttelse","Ytelse","Programmer","Mine filer","Plasslinse","Skylagring","Mine verktøy","Min aktivitet"][id]}
    var icon:String {["sparkles","paintbrush.fill","shield.lefthalf.filled","speedometer","square.grid.2x2.fill","folder.fill","circle.hexagongrid.fill","icloud.fill","wrench.and.screwdriver.fill","waveform.path.ecg"][id]}
    var intro:String {["Få oversikt over lagring, apper og ytelse med én skanning.","Finn hurtigbuffer, logger og lokale e-postvedlegg.","Se apper og erklærte tilganger. Virussøk ligger i Mine verktøy.","Se aktive prosesser og bakgrunnsoppgaver.","Se installerte apper, versjoner og installasjonsfiler.","Finn duplikater, lignende bilder og store eller gamle filer.","Utforsk hvilke mapper og filer som tar mest plass.","Se størrelsen på filer i lokale skymapper. Frigjør lokale kopier av synkroniserte iCloud-filer.","",""][id]}
}
struct Entry:Identifiable {
    let url:URL, group:String, size:Int64, detail:String, allowed:Bool
    let projectStamp:UInt64?
    let original:URL?
    let owner:URL?
    let identity:Data?, modified:Date?
    var id:String {(owner?.path ?? "")+group+"|"+url.path+(group=="Prosesser" ? detail:"")}
    var name:String {url.lastPathComponent}
    init(_ u:URL,_ g:String,_ s:Int64,_ d:String="",_ editable:Bool=false,owner:URL?=nil,projectStamp:UInt64?=nil,original:URL?=nil){
        self.original=original
        self.projectStamp=projectStamp
        self.owner=owner;url=u;group=g;size=s;detail=d
        let a=try? fm.attributesOfItem(atPath:u.path)
        identity=(try? u.resourceValues(forKeys:[.fileResourceIdentifierKey]))?.fileResourceIdentifier as? Data
        modified=a?[.modificationDate] as? Date
        let protected = editable ? ProtectedPaths.paths : []
        allowed=editable && (protected.isEmpty || !ProtectedPaths.covers(u.standardizedFileURL.path,paths:protected)) && a?[.type] as? FileAttributeType != .typeSymbolicLink && modified != nil
    }
    var bulkEligible:Bool {
        guard allowed else{return false}
        return url.path.utf8CString.withUnsafeBytes { buffer in
            !klar_review_only(buffer.bindMemory(to:UInt8.self).baseAddress,buffer.count-1)
        }
    }
    func validate(isolating:Bool=false) throws {
        let current=Entry(URL(fileURLWithPath:url.path),group,size,"",true)
        guard identity != nil,(allowed || (isolating && group=="ClamAV-funn")),current.allowed,modified==current.modified,identity==current.identity,
              url.standardizedFileURL.path==url.resolvingSymlinksInPath().path,
              url.path != Bundle.main.bundlePath, url.pathComponents.count>2,
              !NSWorkspace.shared.runningApplications.contains(where:{$0.bundleURL?.path==url.path || (owner != nil && $0.bundleURL==owner)})
        else {throw CocoaError(.fileWriteNoPermission)}
    }
    func verifyCopy() throws {
        guard let original else {return}
        let reader=Scanner()
        var old=stat(),now=stat()
        guard original.path != url.path,
              original.resolvingSymlinksInPath().path==original.standardizedFileURL.path,
              lstat(original.path,&old)==0,old.st_mode & S_IFMT == S_IFREG,
              old.st_size==size else {throw CocoaError(.fileReadInvalidFileName)}
        guard let first=reader.digest(original),let second=reader.digest(url),first==second else {throw CocoaError(.fileReadCorruptFile)}
        guard lstat(original.path,&now)==0,old.st_dev==now.st_dev,old.st_ino==now.st_ino,
              old.st_ctimespec.tv_sec==now.st_ctimespec.tv_sec,old.st_ctimespec.tv_nsec==now.st_ctimespec.tv_nsec
              else {throw CocoaError(.fileReadUnknown)}
    }
    func preflight() throws {
        try verifyCopy()
        try validate()
        try validateProject()
    }
    func move() throws {
        try preflight()
        try fm.trashItem(at:url,resultingItemURL:nil)
    }
    func validateProject() throws {
        if group=="Prosjektfiler" {
            guard let projectStamp,let info=inspectProject(url),info.stamp==projectStamp,info.size==size else {throw CocoaError(.fileWriteNoPermission)}
        }
    }
}
func command(_ path:String,_ args:[String])->String {
    let task=Process(),pipe=Pipe()
    task.executableURL=URL(fileURLWithPath:path);task.arguments=args;task.standardOutput=pipe;task.standardError=FileHandle.nullDevice
    do {try task.run()} catch {return ""}
    return String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
}
final class Scanner {
    var additionalRoots=[URL]()
    var plan=Set(parts)
    var check=false,antivirus=""
    var rows=[Entry](), skipped=0
    var denied=Set<String>()
    private func note(_ path:String, _ code:Int32){
        if code==EPERM || code==EACCES {denied.insert(path)}
    }
    var update:((String)->Void)?
    var inspected=0
    var last=Date.distantPast
    func report(_ u:URL){
        inspected+=1
        if Date().timeIntervalSince(last)>0.12 {last=Date();update?(u.lastPathComponent)}
    }
    let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.contentModificationDateKey,.isUbiquitousItemKey]
    func list(_ u:URL)->[URL] {
        do {return try fm.contentsOfDirectory(at:u,includingPropertiesForKeys:Array(keys),options:.skipsHiddenFiles)}
        catch {
            let e=error as NSError
            if e.domain==NSCocoaErrorDomain && e.code==NSFileReadNoSuchFileError {return []}
            skipped+=1
            if e.domain==NSCocoaErrorDomain && e.code==NSFileReadNoPermissionError {denied.insert(u.path)}
            if e.domain==NSPOSIXErrorDomain {note(u.path,Int32(e.code))}
            if let cause=e.userInfo[NSUnderlyingErrorKey] as? NSError,cause.domain==NSPOSIXErrorDomain {note(u.path,Int32(cause.code))}
            return []
        }
    }
    func walk(_ root:URL,packages:Bool=false,visit:(URL,URLResourceValues)->Void) {
        guard let en=fm.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:packages ? [.skipsHiddenFiles,.skipsPackageDescendants] : [.skipsHiddenFiles],errorHandler:{_,_ in self.skipped+=1;return true}) else {skipped+=1;return}
        for case let u as URL in en {
            if Task.isCancelled {return}
            report(u)
            autoreleasepool {
                guard let v=try? u.resourceValues(forKeys:keys) else {skipped+=1;return}
                if v.isSymbolicLink==true {en.skipDescendants();return}
                if v.isRegularFile==true {visit(u,v)}
            }
        }
    }
    func size(_ u:URL)->Int64 {
        guard let v=try? u.resourceValues(forKeys:keys),v.isSymbolicLink != true else {return 0}
        if v.isDirectory != true {return Int64(v.fileSize ?? 0)}
        report(u)
        var failures:Int64=0
        let n=u.withUnsafeFileSystemRepresentation { path in
            klar_size_report(path,&failures,{Task.isCancelled},Unmanaged.passUnretained(self).toOpaque()){ context,bytes,count,code in
                guard let context,let bytes else{return}
                let text=String(decoding:UnsafeBufferPointer(start:bytes,count:count),as:UTF8.self)
                Unmanaged<Scanner>.fromOpaque(context).takeUnretainedValue().note(text,code)
            }
        }
        skipped+=Int(failures)
        return max(n,0)
    }
    func referenceSize(_ u:URL)->Int64 {
        var total:Int64=0
        walk(u){_,v in total+=Int64(v.fileSize ?? 0)}
        return total
    }
    func add(_ u:URL,_ g:String,_ editable:Bool=false) {
        for f in list(u) {
            if Task.isCancelled {return}
            if g=="Hurtigbuffer",f.lastPathComponent=="Google" {
                add(f.appendingPathComponent("Chrome"),"Nettleserbuffer",true)
                continue
            }
            let browser = ["com.apple.Safari","Firefox","BraveSoftware","com.microsoft.edgemac","org.mozilla.firefox","Microsoft Edge","com.google.Chrome"].contains(f.lastPathComponent)
            let before=skipped
            let bytes=size(f)
            guard !denied.contains(f.path) else{continue}
            let complete=before==skipped
            rows.append(Entry(f,g=="Hurtigbuffer" && browser ? "Nettleserbuffer":g,bytes,complete ? "":"Ufullstendig lesing",editable && complete))
        }
    }
    func digest(_ u:URL)->SHA256.Digest? {
        let fd=open(u.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else{skipped+=1;return nil}
        let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? f.close()}
        var hash=SHA256()
        do {
            while let data=try f.read(upToCount:1048576), !data.isEmpty {
                if Task.isCancelled {return nil}
                hash.update(data:data)
            }
            return hash.finalize()
        } catch {skipped+=1;return nil}
    }
    func visual(_ u:URL,_ index:OpaquePointer,_ id:Int64)->Int64? {
        guard let src=CGImageSourceCreateWithURL(u as CFURL,nil),
              let img=CGImageSourceCreateThumbnailAtIndex(src,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:64] as CFDictionary),
              let c=CGContext(data:nil,width:9,height:8,bitsPerComponent:8,bytesPerRow:9,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:0),let p=c.data?.assumingMemoryBound(to:UInt8.self) else {return nil}
        c.draw(img,in:CGRect(x:0,y:0,width:9,height:8))
        return klar_image(index,p,id)
    }
    private(set) var filePasses=0
    static func downloadAgent(_ url:URL)->String? {
        var buffer=[UInt8](repeating:0,count:1024)
        let count=buffer.withUnsafeMutableBytes { raw in
            getxattr(url.path,"com.apple.quarantine",raw.baseAddress,raw.count,0,XATTR_NOFOLLOW)
        }
        guard count>0 else{return nil}
        let fields=String(decoding:buffer.prefix(count),as:UTF8.self).split(separator:";",omittingEmptySubsequences:false)
        guard fields.count>=3 else{return nil}
        let name=String(fields[2])
        guard !name.isEmpty,name.count<=48,name.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
        return name
    }
    func universalApps(){
        for dir in [URL(fileURLWithPath:"/Applications"),home.appendingPathComponent("Applications")] {
            for url in list(dir) where url.pathExtension=="app" {
                if Task.isCancelled {return}
                guard let bundle=Bundle(url:url),let arches=bundle.executableArchitectures,arches.count>1,
                      let binary=bundle.executableURL,let length=try? binary.resourceValues(forKeys:[.fileSizeKey]).fileSize else{continue}
                rows.append(Entry(url,"Universelle apper",Int64(length),"Hele hovedfilen • \(arches.count) arkitekturer • kun visning"))
            }
        }
    }
    func files(_ root:URL,_ mode:Area,_ limit:Int64,_ days:Int,afterInstallers:(()->Void)?=nil) {
        guard let index=klar_index_create() else {skipped+=1;return}
        defer {klar_index_free(index)}
        var files=[(url:URL,size:Int64)]()
        let downloadsPrefix=home.appendingPathComponent("Downloads").path+"/"
        let roots=mode == .files ? [root]+additionalRoots:[root]
        for base in roots {
        if Task.isCancelled {return}
        filePasses+=1
        walk(base,packages:true){u,v in
            let n=Int64(v.fileSize ?? 0)
            guard n>0 else{return}
            let ext=u.pathExtension
            let flags=ext.utf8CString.withUnsafeBytes{buf in
                klar_file_flags(buf.bindMemory(to:UInt8.self).baseAddress,buf.count-1,n,limit,-(v.contentModificationDate?.timeIntervalSinceNow ?? 0),Int32(clamping:days))
            }
            let type=flags & 7
            if mode == .apps || afterInstallers != nil {
                if type==4{rows.append(Entry(u,"Installasjonsfiler",n,"",true))}
                if mode == .apps {return}
            }
            let path=u.path
            if mode == .files {
                if path.hasPrefix(downloadsPrefix),let name=Self.downloadAgent(u) {
                    rows.append(Entry(u,"Lastet ned med "+name,n,"Kilde fra filmetadata",true))
                }
                let g=["Andre filer","Store filer","Gamle filer","Lokale KI-modeller","Installasjonsfiler"][Int(type)]
                rows.append(Entry(u,g,n,v.contentModificationDate?.formatted(date:.abbreviated,time:.omitted) ?? "",true))
            }
            if v.isUbiquitousItem==true || path.contains("/Library/CloudStorage/") || path.contains("/Library/Mobile Documents/") {return}
            let id=Int64(files.count)
            files.append((u,n))
            if mode == .files,flags & 8 != 0,
               let match=visual(u,index,id),match>=0 {
                rows.append(Entry(u,"Lignende bilder",n,"Ligner "+files[Int(match)].url.path,true))
            }
        }
        }
        if Task.isCancelled {return}
        afterInstallers?()
        var candidates=[Int]()
        var ids=[UInt32](repeating:0,count:files.count)
        var scratch=ids
        let count=klar_groups(files.map(\.size),files.count,&ids,&scratch)
        for candidate in ids.prefix(count) {
            if Task.isCancelled {return}
            let id=Int64(candidate)
            let file=files[Int(id)]
            report(file.url)
            let first=file.url.withUnsafeFileSystemRepresentation{klar_sample(index,$0,file.size,id,O_NOFOLLOW|O_NONBLOCK)}
            if first == -3 {skipped+=1;continue}
            if first == -2 {continue}
            if first>=0 {candidates.append(Int(first))}
            candidates.append(Int(id))
        }
        if Task.isCancelled {return}
        var seen=[SHA256.Digest:URL]()
        // Decode each candidate URL once, preserving the original selection order.
        var keyed=[(id:Int,path:String)]()
        keyed.reserveCapacity(candidates.count)
        for id in candidates {
            if Task.isCancelled {return}
            keyed.append((id,files[id].url.path))
        }
        keyed.sort { $0.path < $1.path }
        for (id,_) in keyed {
            if Task.isCancelled{return}
            let (u,n)=files[id]
            report(u)
            guard let h=digest(u) else {continue}
            if let original=seen[h] {rows.append(Entry(u,"Duplikater",n,"Identisk med "+original.path,true,original:original))}
            else {seen[h]=u}
        }
    }
    private final class SignatureResults: @unchecked Sendable {
        private let lock=NSLock()
        private var entries=[Entry]()
        func append(_ e:Entry) {lock.lock();defer{lock.unlock()};entries.append(e)}
        func sorted()->[Entry]{entries.sorted{$0.url.path<$1.url.path}}
    }
    private static func signature(_ u:URL)->Entry {
        var code:SecStaticCode?
        let flags=SecCSFlags(rawValue:0)
        var status=SecStaticCodeCreateWithPath(u as CFURL,flags,&code)
        if let code {status=SecStaticCodeCheckValidity(code,flags,nil)}
        return Entry(u,status==0 ? "Gyldig signatur":"Må undersøkes",0,status==0 ? "Signatur kontrollert":(SecCopyErrorMessageString(status,nil) as String? ?? "Feil \(status)"))
    }
    func apps(_ mode:Area, incremental:Bool=false) {
        var signatures=[URL]()
        for dir in [URL(fileURLWithPath:"/Applications"),home.appendingPathComponent("Applications")] {
            for u in list(dir) where u.pathExtension=="app" {
                if Task.isCancelled{return}
                report(u)
                let b=Bundle(url:u)
                let version=b?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "–"
                if mode == .apps {
                    rows.append(Entry(u,"Installerte apper",size(u),"v"+version+" • "+(b?.bundleIdentifier ?? ""),u.path != Bundle.main.bundlePath))
                    if let bid=b?.bundleIdentifier,bid.split(separator:".").count>=2,bid.range(of:"^[A-Za-z0-9][A-Za-z0-9.-]+$",options:.regularExpression) != nil {
                        for path in ["Caches/"+bid,"Logs/"+bid,"Preferences/"+bid+".plist","HTTPStorages/"+bid,"WebKit/"+bid,"Saved Application State/"+bid+".savedState","Application Scripts/"+bid,"Application Support/"+bid,"Cookies/"+bid+".binarycookies"] {
                            let file=home.appendingPathComponent("Library/"+path)
                            if fm.fileExists(atPath:file.path) {
                                let personal=path.hasPrefix("Application ")
                                rows.append(Entry(file,personal ? "Lokale appdata":"Tilknyttede filer",size(file),personal ? u.lastPathComponent+" • kan inneholde personlige dokumenter":u.lastPathComponent,u.path != Bundle.main.bundlePath,owner:u))
                            }
                        }
                    }
                } else {
                    requests(u,b)
                    signatures.append(u)
                }
            }
        }
        guard !signatures.isEmpty else{return}
        let cache=RecentSignatures.shared
        let reusable=cache.begin(incremental)
        let pending=signatures.filter{!reusable.contains($0.path)}
        var verified=[String]()
        defer{cache.end(verified)}
        for u in signatures where reusable.contains(u.path) {
            rows.append(Entry(u,"Tidligere kontrollert",0,"Gyldig ved forrige kontroll • ingen registrerte endringer. Velg Beskyttelse for ny kontroll."))
        }
        for start in stride(from:0,to:pending.count,by:4) {
            if Task.isCancelled{return}
            let batch=Array(pending.dropFirst(start).prefix(4))
            let result=SignatureResults()
            DispatchQueue.concurrentPerform(iterations:batch.count){ i in
                result.append(Self.signature(batch[i]))
            }
            let entries=result.sorted()
            verified+=entries.filter{$0.group=="Gyldig signatur"}.map{$0.url.path}
            rows+=entries
        }
    }
    func run(_ mode:Area,_ root:URL,_ limit:Int64,_ days:Int,_ progress:@escaping @Sendable (Area,[Entry])->Void) {
        let combined=mode == .smart && plan.isSuperset(of:[.apps,.files])
        func clean() {
            extraCaches()
            if mode == .clean {universalApps()}
            for (path,g,edit) in [("Library/Caches","Hurtigbuffer",true),("Library/Logs","Logger",true),("Library/Developer/Xcode/DerivedData","Utviklerbuffer",true),(".Trash","Papirkurv",false),("Library/Containers/com.apple.mail/Data/Library/Mail Downloads","E-postvedlegg",true),("Library/Application Support/MobileSync/Backup","iOS-kopier",false)] {
                add(home.appendingPathComponent(path),g,edit)
            }
        }
        let overlap=mode == .smart && check && plan.isSuperset(of:[.clean,.guarding])
        let phases=mode == .smart ? parts.filter{plan.contains($0)} : [mode]
        func remaining(){
            for a in phases where a != .guarding && a != .clean {
                if Task.isCancelled{return}
                if combined && a == .files {continue}
                progress(a,rows)
                switch a {
                case .speed:
                    inspectAgents()
                    for dir in ["/Library/LaunchAgents","/Library/LaunchDaemons"] {add(URL(fileURLWithPath:dir),"Bakgrunnstjenester")}
                    for line in command("/bin/ps",["-axo","pid=,rss=,%cpu=,comm="]).split(separator:"\n") {
                        let p=line.split(separator:" ",maxSplits:3)
                        if p.count==4,let rss=Int64(p[1]),rss>10000 {
                            rows.append(Entry(URL(fileURLWithPath:String(p[3])),"Prosesser",rss*1024,"PID \(p[0]) • \(p[2]) % CPU"))
                        }
                    }
                case .apps:
                    if mode != .smart {apps(a);leftoverCandidates()}
                    if combined {files(root,.smart,limit,days){progress(.files,self.rows)}}
                    else {files(root,a,limit,days)}
                case .files:files(root,mode,limit,days)
                case .lens:
                    for u in list(root){
                        if Task.isCancelled{return}
                        let v=try? u.resourceValues(forKeys:keys)
                        let allow=v?.isRegularFile==true && u.path.hasPrefix(home.path+"/") && !u.path.hasPrefix(home.path+"/Library/") && !u.path.contains(".app/")
                        rows.append(Entry(u,"Plassbruk",size(u),"",allow))
                    }
                case .cloud:
                    for dir in list(home.appendingPathComponent("Library/CloudStorage"))+[home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")] {add(dir,dir.lastPathComponent)}
                default:break
                }
            }
        }
        func inspect(){
            var advanced=false
            let result=Shield.inspect(home.appendingPathComponent("Downloads"),duringScan:{
                if overlap {
                    clean()
                    progress(.guarding,self.rows)
                }
                if !Task.isCancelled {self.apps(.guarding,incremental:mode == .smart)}
                // Only this thread mutates Scanner. Keep the pipe request
                // in flight while running the rest of the selected plan.
                if mode == .smart && !Task.isCancelled {
                    advanced=true
                    remaining()
                    if !Task.isCancelled {progress(.guarding,self.rows)}
                }
            }){self.update?($0)}
            antivirus=result.0
            rows+=result.1
            if mode == .smart && !advanced {remaining()}
        }
        if !Task.isCancelled && phases.contains(.clean) {
            progress(.clean,rows)
            if !overlap {clean()}
        }
        if !Task.isCancelled && phases.contains(.guarding) {
            if !overlap {progress(.guarding,rows)}
            if check {inspect()} else {apps(.guarding,incremental:mode == .smart);remaining()}
        } else if !Task.isCancelled {remaining()}
        rows.sort{$0.size>$1.size}
    }
}
