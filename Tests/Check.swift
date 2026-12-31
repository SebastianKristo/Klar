import SwiftUI
@main struct Check {
    @MainActor static func main() async throws {
        setbuf(stdout,nil)
        _=NSApplication.shared
        let status=StatusIcon()
        status.apply(enabled:true)
        let firstIcon=status.item
        precondition(firstIcon?.isVisible==true && firstIcon?.button?.image?.isTemplate==true)
        status.apply(recreate:true,enabled:true)
        precondition(status.item !== firstIcon && status.item?.button?.target === status)
        status.apply(enabled:false)
        precondition(status.item==nil)
        print("OK • menu bar registration, template, refresh and removal")
        let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        for name in ["a","b","c"] {try Data((name=="c" ? "other":"hello").utf8).write(to:root.appendingPathComponent(name))}
        try fm.createSymbolicLink(at:root.appendingPathComponent("link"),withDestinationURL:root)
        let watch=WatchedChanges()
        let baseline=await watch.poll([root])
        precondition(baseline.count==3 && baseline.files.isEmpty)
        let test=root.appendingPathComponent("test.tmp2")
        try Data("watch".utf8).write(to:test)
        let first=await watch.poll([root]),second=await watch.poll([root])
        precondition(first.files.isEmpty && second.files.first?.lastPathComponent=="test.tmp2")
        await watch.acknowledge(second.files)
        let third=await watch.poll([root])
        precondition(third.files.isEmpty)
        try fm.removeItem(at:test)
        print("OK • Rust watcher, callback and acknowledgement")
        let s=Scanner()
        s.run(.files,root,4,180){_,_ in }
        precondition(s.rows.filter{$0.group=="Duplikater"}.count==1 && s.rows.count==4)
        precondition(s.size(root)==15)
        let partial=Scanner();partial.plan=[.files];partial.run(.smart,root,4,180){_,_ in }
        precondition(partial.rows.count==1 && partial.rows.first?.group=="Duplikater")
        let installer=root.appendingPathComponent("sample.dmg")
        try Data("disk".utf8).write(to:installer)
        let combined=Scanner();combined.plan=[.apps,.files]
        combined.run(.smart,root,4,180){_,_ in }
        precondition(combined.filePasses==1 && Set(combined.rows.map(\.group))==["Installasjonsfiler","Duplikater"])
        try fm.removeItem(at:installer)
        let duplicate=s.rows.first{$0.group=="Duplikater"}!
        try duplicate.verifyCopy()
        let review=Model()
        review.rows=s.rows;review.selected=[duplicate.url,duplicate.original!]
        precondition(review.selectedOriginals==[duplicate.original!])
        try Data("edits".utf8).write(to:duplicate.original!)
        do {try duplicate.verifyCopy();fatalError("Different original accepted")} catch {}
        try Data("hello".utf8).write(to:duplicate.original!)
        print("OK • changed original and selection protection")
        let e=Entry(s.rows[0].url,"Test",5,"",true)
        precondition(e.allowed && !e.cloudPathIsSafe && !e.evictable && !e.downloadable)
        try e.preflight()
        precondition(fm.fileExists(atPath:e.url.path))
        try Data("new contents".utf8).write(to:e.url,options:.atomic)
        do {try e.preflight();fatalError("Replacement accepted")} catch {}
        print("OK • duplicates, size, symlink, replaced file")
        let bench=root.appendingPathComponent("benk")
        try fm.createDirectory(at:bench,withIntermediateDirectories:true)
        for i in 0..<300 {try Data("klar".utf8).write(to:bench.appendingPathComponent(String(i)))}
        try Data("ignore".utf8).write(to:bench.appendingPathComponent(".hidden"))
        var legacy=0.0,fast=0.0
        for _ in 0..<4 {
            let start=Date()
            precondition(s.referenceSize(bench)==1200)
            let middle=Date()
            precondition(s.size(bench)==1200)
            legacy+=middle.timeIntervalSince(start);fast+=Date().timeIntervalSince(middle)
        }
        print("Size walk 4x300 Swift \(legacy)s Rust \(fast)s")
        try fm.removeItem(at:bench)
        let _=NSApplication.shared
        func render<V:View>(_ view:V,_ name:String,_ scale:CGFloat) throws {
            let renderer=ImageRenderer(content:view)
            renderer.scale=scale
            guard let cg=renderer.cgImage else {fatalError()}
            let bitmap=NSBitmapImageRep(cgImage:cg)
            if name=="Klar-nettverk" || name=="Klar-status" || name=="Klar-lagring" {
                for x in [8,200,419,422,cg.width-8] {
                    for y in [3,cg.height-8] {
                        guard let c=bitmap.colorAt(x:x,y:y)?.usingColorSpace(.sRGB) else {fatalError("Missing menu color")}
                        precondition(c.alphaComponent>0.99 && c.blueComponent>c.redComponent+0.055,"Menu background at \(x), \(y)")
                    }
                }
            }
            if name==".checks/minimum" || name=="Klar-skanning" || name=="Klar-start" || name=="Klar-resultat" {
                for x in stride(from:20,to:cg.width-20,by:10) {
                    for y in [2,18,28,40,cg.height-3] {precondition((bitmap.colorAt(x:x,y:y)?.alphaComponent ?? 0)>0.99)}
                }
            }
            let data=bitmap.representation(using:.png,properties:[:])
            try data!.write(to:URL(fileURLWithPath:name+".png"))
        }
        let folder=root.appendingPathComponent(".build")
        try fm.createDirectory(at:folder,withIntermediateDirectories:false)
        try Data("test".utf8).write(to:folder.appendingPathComponent("sample"))
        let projects=Scanner()
        projects.projects(root)
        precondition(projects.rows.isEmpty)
        try Data("test".utf8).write(to:root.appendingPathComponent("Package.swift"))
        projects.projects(root)
        precondition(projects.rows.count==1 && projects.rows.first?.size==4)
        let checked=projects.rows[0]
        try checked.validateProject()
        try Data("new data".utf8).write(to:folder.appendingPathComponent("sample"))
        do {try checked.validateProject();fatalError("Changed build file accepted")} catch {}
        precondition(ProtectedPaths.covers("/a/b",paths:["/a/b/private"]))
        precondition(ProtectedPaths.covers("/A/b/c",paths:["/a/b"]))
        precondition(!ProtectedPaths.covers("/a/b2",paths:["/a/b"]))
        print("OK • protected paths, project markers")
        let boxes=[root.appendingPathComponent("first"),root.appendingPathComponent("second")]
        for box in boxes {try fm.createDirectory(at:box,withIntermediateDirectories:true);try Data("sample".utf8).write(to:box.appendingPathComponent("test"))}
        precondition(uniqueRoots(boxes+[root]).count==1)
        let across=Scanner();across.additionalRoots=[boxes[1]];across.files(boxes[0],.files,10,99)
        precondition(across.rows.filter{$0.group=="Duplikater"}.count==1)
        var large=Data(repeating:42,count:262144)
        for i in 0..<4 {
            if i==2 {large[35000]=17}
            if i==3 {large[1]=73}
            try large.write(to:boxes[0].appendingPathComponent("big-"+String(i)))
        }
        let sampled=Scanner()
        sampled.files(boxes[0],.files,100,180)
        precondition(sampled.rows.filter{$0.group=="Duplikater"}.map(\.name)==["big-1"])
        print("OK • Rust candidate filter and SHA-256 verification")
        let vault=Vault(boxes[0]),sample=boxes[0].appendingPathComponent("test")
        try vault.isolate(Entry(sample,"ClamAV-funn",6))
        guard let saved=vault.records().first else {print("Vault error",vault.folder.path,try fm.contentsOfDirectory(atPath:vault.folder.path));exit(1)}
        try Data("new".utf8).write(to:sample)
        do {try vault.restore(saved);fatalError("overwrote replacement")} catch {}
        try fm.removeItem(at:sample)
        try vault.restore(saved)
        precondition((try? Data(contentsOf:sample))==Data("sample".utf8))
        let subfolder=boxes[0].appendingPathComponent("nested",isDirectory:true)
        try fm.createDirectory(at:subfolder,withIntermediateDirectories:true)
        let inner=subfolder.appendingPathComponent("file")
        try Data("sample".utf8).write(to:inner)
        try vault.isolate(Entry(inner,"ClamAV-funn",6))
        guard let record=vault.records().first else {fatalError("missing record")}
        try fm.removeItem(at:subfolder)
        try fm.createSymbolicLink(at:subfolder,withDestinationURL:boxes[1])
        do {try vault.restore(record);fatalError("symlink restored")} catch {}
        try fm.removeItem(at:subfolder)
        try fm.createDirectory(at:subfolder,withIntermediateDirectories:true)
        try vault.restore(record)
        precondition((try? Data(contentsOf:inner))==Data("sample".utf8))
        print("OK • nested quarantine and symlink rejection")
        for box in boxes {try fm.removeItem(at:box)}
        print("OK • multiple roots, isolate, collision, restore")
        for source in [MailSelection.read,MailSelection.focus([1,2])] {
            var err:NSDictionary?
            guard NSAppleScript(source:source)?.compileAndReturnError(&err)==true else {print(err ?? [:]);exit(1)}
        }
        print("OK • Mail script syntax only")
        let model=Model()
        let mock=Shield.parse(root.appendingPathComponent("b").path+": Example.Test FOUND\nScanned files: 1",status:1,folder:root)
        precondition(mock.1.count==1 && mock.1[0].name=="b")
        precondition(Shield.parse("",status:2,folder:root).0.contains("ufullstendig"))
        if Shield.version.contains("Database") {
            let report=Shield.inspect(root){_ in}
            print(report.0)
            precondition(report.1.isEmpty && !report.0.contains("ufullstendig"))
        }

        let native=Reading.read()
        precondition(native.ram>0 && !native.apps.isEmpty)
        print("Native stats",native.apps.count,native.counters.count,native.charge)
        var samples=[Load]()
        var memory=[Double]()
        for x in [-1920,0,1200] {
            for width in [390,730,850,1440,1900] {
                let bounds=CGRect(x:x,y:80,width:width,height:590)
                for offset in [0,width/2,width-15] {
                    let plan=MenuPlacement(bounds:bounds,anchor:CGPoint(x:x+offset,y:680))
                    precondition(bounds.contains(plan.frame(false)) && bounds.contains(plan.frame(true)))
                    precondition(plan.narrow == (width<840))
                }
            }
        }
        var example=Reading()
        example.externalPower=true;example.power="Lader";example.battery.watts = -6.8;example.battery.adapter=20
        example.updateEnergy()
        precondition(example.flow.contains("Tappes") && example.power=="Tilkoblet strøm")
        example.battery.watts=4.5
        precondition(example.flow.contains("Lader"))
        print("OK • battery direction and menu edges")
        var snapshot=native
        var traffic=[(Double,Double)]()
        var prev=ProcessorSample.read()!
        for tick in 0..<40 {
            try await Task.sleep(for:.milliseconds(250))
            if tick%8==7 {
                snapshot=Reading.read(previous:snapshot)
                memory.append(snapshot.memory*100)
                traffic.append((Double(snapshot.network.0),Double(snapshot.network.1)))
            }
            let now=ProcessorSample.read()!
            if let load=now.load(since:prev){samples.append(load)}
            prev=now
        }
        precondition(samples.count>30 && samples.allSatisfy{$0.busy>=0 && $0.busy<100.001})
        precondition(snapshot.storage.total>0 && snapshot.storage.used+snapshot.storage.free==snapshot.total)
        await FanControl.shared.refresh()
        try render(MenuContent(m:model,initial:snapshot,expanded:0,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-lagring",1)
        try render(MenuContent(m:model,initial:snapshot,expanded:7,initialVersion:Shield.version,samples:samples,memorySamples:memory).fixedSize(),"Klar-status",1)
        try render(MenuContent(m:model,initial:snapshot,expanded:4,initialVersion:Shield.version,samples:samples,networkSamples:traffic).fixedSize(),"Klar-nettverk",1)
        try render(MenuContent(m:model,initial:snapshot,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-meny",1)
        try render(MenuContent(m:model,initial:snapshot,expanded:3,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-CPU",1)
        try render(MenuContent(m:model,initial:snapshot,expanded:1,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-minne",1)
        try render(MenuContent(m:model,initial:snapshot,expanded:2,initialVersion:Shield.version,samples:samples,battery:BatteryHealth.read()).fixedSize(),"Klar-batteri",1)
        try render(CleanupProgress(processed:16,total:23,name:"Eksempel.cache",stopping:false,stop:{}).environment(\.colorScheme,.dark),"Klar-opprydding",1)
        print("Sensor • capacity",snapshot.battery.capacity ?? 0,"top MB",(snapshot.apps.map{$0.2}.max() ?? 0) / 1000000,"RPM",snapshot.fan.rpm,"max",snapshot.fan.limit,"W",snapshot.battery.watts ?? 0,"cycles",snapshot.battery.cycles ?? -1)
        print("W adapter",snapshot.battery.adapter ?? 0,snapshot.flow,"°C",snapshot.monitor.cpuTemp,snapshot.monitor.gpuTemp,"GPU",snapshot.monitor.gpu ?? -1,"cores",snapshot.monitor.cores.count)
        try render(LiveMonitor(data:snapshot,close:{}).frame(width:420).background(Color(0x180d46)).foregroundStyle(.white).environment(\.colorScheme,.dark),"Klar-oversikt",2)
        try render(MenuContent(m:model,initial:snapshot,expanded:8,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-system",1)
        var change=KlarMemoryChange()
        precondition(klar_memory_change([100,101,20,300,302,2],512,&change)==1 && change.delta==200)
        precondition(klar_free_bytes()>=0)
        let series=KlarSeries.summarize([10,90,80,90,90,85],range:2)
        precondition(series.mean==87.5 && series.peak==90 && series.recent==87 && series.consecutive==5)
        var scriptError:NSDictionary?
        let parsedScript=NSAppleScript(source:MemoryCare.purgeScript)
        precondition(parsedScript?.compileAndReturnError(&scriptError)==true)
        print("OK • Rust summary and file cache script syntax only")
        print("Klar released",klar_release_unused(),"bytes")
        try render(MenuContent(m:model,initial:snapshot,expanded:6,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-vern",1)
        let json=#"{"casks":[{"name":"example","installed_versions":["1"],"current_version":"2"},{"name":"--flag","installed_versions":["1"],"current_version":"2"}]}"#
        precondition(Catalog.parse(json)?.count==1)
        let formulas=#"{"casks":[],"formulae":[{"name":"demo","installed_versions":["1"],"current_version":"2"}]}"#
        precondition(Catalog.parse(formulas)?.first?.formula==true)
        try render(Guide().environment(\.colorScheme,.dark),"Klar-oppsett",1)

        if Utility.binary("clamscan")==nil {precondition(Utility.antivirus.run(root.path).status != 0)}
        print("OK • catalog and missing-engine handling")
        try render(MainView(m:model).frame(width:1100,height:690).environment(\.colorScheme,.dark),"Klar-start",1)
        model.current="Eksempel.txt";model.stage = .clean;model.rows=s.rows.filter{$0.group=="Duplikater"}
        try render(MainView(m:model).frame(width:1100,height:690).environment(\.colorScheme,.dark),"Klar-skanning",1)
        model.inspected=1264
        try render(MenuContent(m:model,initial:snapshot,initialVersion:Shield.version,samples:samples).fixedSize(),"Klar-aktivitet",1)
        model.stage = .files
        try render(MainView(m:model).frame(width:962,height:675).environment(\.colorScheme,.dark),".checks/minimum",1)
        model.stage=nil;model.done=true;model.detail = .files;precondition(model.scoped.count==1);model.detail=nil
        try render(MainView(m:model).frame(width:1100,height:690).environment(\.colorScheme,.dark),"Klar-resultat",1)
        model.area = .lens; model.rows=(1...5).map {Entry(root.appendingPathComponent("Mappe "+String($0)),"Plassbruk",Int64(6000000000-$0*950000000))}
        try render(MainView(m:model).frame(width:1100,height:690).environment(\.colorScheme,.dark),".checks/lens",1)
        try render(BubbleField(entries:model.rows,select:{_ in}).frame(width:420,height:440).background(Color(0x141838)).foregroundStyle(.white),"Klar-bobler",1)
        let demo=Model()
        demo.done=true;demo.lens=root.appendingPathComponent("Dokumenter",isDirectory:true)
        try fm.createDirectory(at:demo.lens,withIntermediateDirectories:true)
        let names=["Prosjektarkiv.zip","Videoer","Fotobibliotek","Teksturer","Ferie","Klipp.mov","Lyd.wav","Bilder"]
        for (index,name) in names.enumerated(){
            let directory = !name.contains(".")
            let u=demo.lens.appendingPathComponent(name,isDirectory:directory)
            if directory {try fm.createDirectory(at:u,withIntermediateDirectories:true)}
            else {try Data([1]).write(to:u)}
            let length=Int64(6000000000-index*820000000)
            demo.rows.append(Entry(u,"Plassbruk",length,"",!directory))
        }
        let taggedFile=demo.rows[0].url
        let tag="0081;00000000;Safari;test"
        let wrote=tag.withCString{setxattr(taggedFile.path,"com.apple.quarantine",$0,tag.utf8.count,0,XATTR_NOFOLLOW)}
        precondition(wrote==0 && Scanner.downloadAgent(taggedFile)=="Safari")
        precondition(demo.rows[0].allowed && !demo.rows[1].allowed)
        print("OK • source metadata and lens selection")
        demo.selected=[demo.rows[0].url]
        for area:Area in [.lens,.clean,.files,.guarding,.speed,.cloud,.apps] {
            demo.area=area;demo.done=area != .cloud
            if area == .apps {demo.receipt="Homebrew fullførte oppdateringen av eksempelappen."}
            if area == .clean {
                demo.selected=[]
                demo.rows=[Entry(demo.rows[0].url,"Hurtigbuffer",1540000000,"",true),Entry(demo.rows[1].url,"Papirkurv",425000000),Entry(demo.rows[2].url,"Utviklerbuffer",975000000)]
            }
            if area == .files {demo.rows=s.rows}
            if area == .guarding {demo.rows=[]}
            try render(MainView(m:demo).frame(width:1172,height:702).environment(\.colorScheme,.dark),"Klar-Visning-"+area.title,1)
        }
        try render(ZStack{RoundedRectangle(cornerRadius:220).fill(LinearGradient(colors:[Color(0x854bf8),Color(0x3c246b)],startPoint:.topLeading,endPoint:.bottomTrailing)).frame(width:840,height:840);DisplayArt().scaleEffect(2.15);Image(systemName:"sparkles").font(.system(size:190)).foregroundStyle(.white).offset(x:220,y:160)}.frame(width:1024,height:1024),"Icon",1)
    }
}
