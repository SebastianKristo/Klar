using System;
using System.IO;
using System.Linq;
using System.Threading;
using KlarWin;
var marker=System.Text.Encoding.UTF8.GetBytes("KLAR_AV_READY");
if(Native.klar_av_phase(1,marker,(nuint)marker.Length)!=2 || Native.klar_av_preload(1,0)!=0 || Native.klar_av_preload(2,1)!=1)
    throw new Exception("worker status ABI");
if(Native.klar_av_limit_workers(8,2)!=1 || Native.klar_av_limit_workers(8,1)!=2)throw new Exception("pressure ABI");
if(Native.klar_digest_workers(8,3,1)!=1 || Native.klar_scan_workers(8,48,0,1,8)!=2)throw new Exception("scan scheduling ABI");
if(Native.klar_defender_event(1121)!=4 || Native.klar_defender_event(1122)!=5 || Native.klar_defender_event(1129)!=6)throw new Exception("ASR ABI");
if(Native.DefenderState("1111")!=1 || Native.DefenderState("1110")!=2 ||
   Native.DefenderState("1?11")!=0 || Native.klar_defender_event(1118)!=3)
    throw new Exception("Defender status ABI");
if(Native.klar_av_windows_pressure(95)!=2 || Native.klar_av_retention(900,0,1,0,2,1)!=0 ||
    Native.klar_av_retention(900,0,1,1,2,1)!=60 || Native.klar_av_retention(900,0,1,1,1,0)!=0)
    throw new Exception("engine retention ABI");
if(Native.klar_live_incomplete(3,1,0,1,1)!=2 || Native.klar_live_incomplete(48,10,38,0,0)!=0)
    throw new Exception("live coverage ABI");
if(Native.klar_av_idle_seconds(900,0,1)!=60 || Native.klar_av_idle_seconds(300,2,1)!=0)
    throw new Exception("worker lifetime ABI");
if(Native.GuardFlags("directory",false,true)!=32 || Native.klar_guard_deadline(0,9900,350)!=10000)throw new Exception("directory ABI");
if(Native.klar_guard_wait(0,0,0,0)!=0 || Native.klar_guard_wait(0,0,1,45)!=45)throw new Exception("guard wake ABI");
if(Native.klar_guard_poll(48,0)!=10 || Native.klar_guard_poll(0,42)!=30000)throw new Exception("guard backoff");
if(!Native.Due([10,7,3,7,8],7).SequenceEqual(new uint[]{2,1,3}))throw new Exception("queue ABI");
if(Native.GuardFlags("report",true)!=16 || Native.GuardFlags(@"C:\$Recycle.Bin\a.exe",true)!=0 ||
    Native.klar_av_parallelism(2,400)!=2)throw new Exception("guard scope");
if(Native.klar_guard_delay(Native.GuardFlags(@"C:\Temp\rapport.pdf.exe"))!=350 ||
   Native.klar_guard_delay(Native.GuardFlags(@"C:\Startup\example.lnk"))!=500 ||
   Native.GuardFlags("notes.txt")!=0)throw new Exception("guard ABI");
if(Native.VersionKey("4.10.0")<=Native.VersionKey("4.9.99")||Native.VersionKey("4.0.0.exe")!=-1||
    Native.klar_health(10,20,30,0)!=100 || Native.Plot(new double[]{0,50,100})[4]!=0.5)
    throw new Exception("dashboard ABI");
if(!Native.Leaders([1,8,2,-1,7,7,5]).SequenceEqual(new[]{1,4,5,6,2})||Native.klar_process_cpu(0,100,1,100,2)!=50) throw new Exception("process ABI");
if(Native.Badge(0xff7722,2)[3]!=0 || Native.klar_gauge(10,2)!=2)throw new Exception("shared badges");
var root=OperatingSystem.IsMacOS()?Directory.CreateDirectory(Path.Combine("/private/tmp",Guid.NewGuid().ToString())):Directory.CreateTempSubdirectory();
try {
    if(Environment.GetEnvironmentVariable("KLAR_TEST_FEED") is string feed) {
        var release=await KlarRelease.Check(feed);
        var json=System.Text.Json.JsonSerializer.Serialize(release);
        try {
            KlarRelease.Validate(System.Text.Encoding.UTF8.GetBytes(json.Replace(release.version,"99.99.99")));
            throw new Exception("accepted changed version");
        } catch(InvalidDataException){}
        File.WriteAllText(Path.Combine(root.FullName,"Klar-Windows-x64.zip"),"broken");
        var stage=Path.Combine(root.FullName,"stage");
        try {
            await release.Stage(root.FullName,stage);
            throw new Exception("accepted changed archive");
        } catch(InvalidDataException){}
        await release.Stage(feed,stage);
        Console.WriteLine("Windows OK "+release.version);
        Directory.Delete(stage,true);
        File.Delete(Path.Combine(root.FullName,"Klar-Windows-x64.zip"));
    }
    var archive=Path.Combine(root.FullName,"prøve.ZIP");
    File.WriteAllBytes(archive,new byte[65536]);
    var sortedIndices=Native.ScanOrder([0,70000,90000,70000],out var maximumCost);
    if(maximumCost!=90000 || !sortedIndices.SequenceEqual(new uint[]{2,1,3,0}))throw new Exception("ordering ABI");
    if(Native.ScanCost(new FileInfo(archive))!=12UL*65536)throw new Exception("archive priority ABI");
    File.Delete(archive);
    var a=Path.Combine(root.FullName,"a.msi");
    var b=Path.Combine(root.FullName,"b");
    File.WriteAllText(a,"same");
    File.WriteAllText(b,"same");
    File.SetLastWriteTimeUtc(b,DateTime.UtcNow.AddDays(-190));
    File.WriteAllText(Path.Combine(root.FullName,"c"),"else");
    Directory.CreateSymbolicLink(Path.Combine(root.FullName,"loop"),root.FullName);
    Report Read(bool temp=false)=>Scan.Run(root.FullName,temp,CancellationToken.None,_=>{});
    var r=Read();
    if(r.Count!=3||r.Items.Count!=4||r.Skipped!=1||Read(true).Items.Count!=1)throw new Exception("scan");
    var copy=r.Items.Single(f=>f.Group=="Duplikater");
    if(!Scan.Verified(copy,CancellationToken.None))throw new Exception("digest");
    File.WriteAllText(a,"edit");
    if(Scan.Verified(copy,CancellationToken.None))throw new Exception("original changed");
    try{Scan.Run(root.FullName,false,new CancellationToken(true),_=>{});throw new Exception("cancel");}catch(OperationCanceledException){}
    var nested=Directory.CreateDirectory(Path.Combine(root.FullName,"nested"));
    var big=new byte[200000];
    File.WriteAllBytes(Path.Combine(nested.FullName,"first"),big);
    File.WriteAllBytes(Path.Combine(nested.FullName,"copy"),big);
    big[20000]=2;
    File.WriteAllBytes(Path.Combine(nested.FullName,"different"),big);
    var fresh=Read();
    if(fresh.Items.Count(x=>x.Original!=null)!=1)throw new Exception("sample collision");
    var sizesOnly=Scan.Run(root.FullName,false,CancellationToken.None,_=>{},true);
    if(sizesOnly.Items.Count!=6||sizesOnly.Items.Any(x=>x.Original!=null))throw new Exception("size-only");
    if(LensData.Children(sizesOnly.Items,nested.FullName).Count!=3)throw new Exception("nested folder");
    var nodes=LensData.Children(fresh.Items,root.FullName);
    if(nodes.First().Bytes!=600000||!nodes.First().Folder)throw new Exception("lens");
    var discs=Native.Layout(nodes.Select(x=>x.Bytes).ToArray(),0);
    if(discs[0].R<=discs[1].R||Native.klar_advice(4,100,.2,0,1,-1,0)!=1)throw new Exception("native");
    double[] load=new double[2];
    if(!Native.klar_cpu([1,2,3],[11,22,73],load)||load[0]!=10||load[1]!=20||Native.klar_rate(0,20,2)!=10)throw new Exception("stats");
    var sibling=Directory.CreateDirectory(Path.Combine(root.FullName,"nested-two"));
    File.WriteAllBytes(Path.Combine(sibling.FullName,"model.ONNX"),big);
    var multi=Scan.Run(nested.FullName,false,CancellationToken.None,_=>{},false,[nested.FullName,sibling.FullName]);
    if(multi.Count!=4||multi.Items.Count(x=>x.Original!=null)!=2||!multi.Items.Any(x=>x.Group=="Lokale KI-modeller"))throw new Exception("multi-root");
    if(Scan.Roots([nested.FullName,root.FullName,sibling.FullName]).Length!=1)throw new Exception("overlap");
    if(Native.Measure([5,6,98,7,1,8],100)?.Delta!=1||Native.Measure([5],100)!=null||Native.Measure([4,3,5,1,2,1],100)?.Delta!=-3)throw new Exception("memory samples");
    Console.WriteLine("OK: system memory change and incomplete reads");
    var series=Native.Summary([0,90,80,90,90,85],2);
    if(series.Mean!=87.5||series.Peak!=90||series.Recent!=87||series.Consecutive!=5||Native.Summary([]).Valid!=0)throw new Exception("series");
    Console.WriteLine("OK: Rust CPU and memory summaries");
    Native.Capacity disk=default;
    Native.klar_capacity(ref disk,4,100);
    Native.klar_capacity(ref disk,9,100);
    if(disk.Change!=5||disk.Minimum!=4||disk.Used!=91||disk.Fraction!=.91||disk.Deficit!=1)throw new Exception("capacity ABI");
    Native.klar_capacity(ref disk,-1,100);
    if(disk.Total!=0||disk.Maximum!=0)throw new Exception("invalid capacity");
    Console.WriteLine("OK: disk capacity, threshold, session changes and reset");
    Native.Meter meter=default;
    Native.klar_delta(ref meter,5,100);
    Native.klar_delta(ref meter,7,2);
    Native.klar_tick(ref meter,5);
    if(meter.Rate!=19||meter.Peak!=19||meter.Total!=95||meter.Pending!=0)throw new Exception("meter ABI");
    var photos=root.CreateSubdirectory("photos");
    foreach(var name in new[]{"a.jpg","b.jpg","c.jpg","d.jpg","e.jpg","f.jpg"})File.WriteAllText(Path.Combine(photos.FullName,name),name=="f.jpg"?"e.jpg":name);
    byte[] Pixels(Finding f)=>Enumerable.Range(0,72).Select(i=>(byte)(f.Name=="c.jpg"?55:(i%9)*14+(f.Name=="d.jpg"?100:0))).ToArray();
    var visual=Scan.Run(photos.FullName,false,CancellationToken.None,_=>{},thumbnail:Pixels);
    var hit=visual.Items.Single(x=>x.Similar!=null);
    if(hit.Original!=null||hit.Name is not ("a.jpg" or "b.jpg")||visual.Items.Count(x=>x.Original!=null)!=1||LensData.Children(visual.Items,photos.FullName).Count!=6)throw new Exception("visual vs exact");
    Scan.Run(photos.FullName,false,CancellationToken.None,_=>{},true,thumbnail:_=>throw new Exception("unexpected decode"));
    Console.WriteLine("OK: meter ABI, photo matching, flat images, distinct tones, lens counts");
    Console.WriteLine("OK: multi-root, nested selection, shared file categories and size groups");
    Console.WriteLine("OK: Rust FFI, sample collision, lens, CPU, network, recommendations");
    Console.WriteLine("OK: categories, old temp files, link loop, digest, changed original, cancellation");
}finally{root.Delete(true);}
var mixedReport=new LiveReport(1,1,1,0,["test • alert"]);
if(mixedReport.Outcome(3)!=3 || mixedReport.Outcome(4)!=7 ||
   new LiveReport(0,2,0,0,[]).Outcome(2)!=0)throw new Exception("live report");
Console.WriteLine("OK: mixed live report retains alert and incomplete status");
