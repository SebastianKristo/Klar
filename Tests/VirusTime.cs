using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Diagnostics;
using KlarWin;

var root=OperatingSystem.IsMacOS()?Directory.CreateDirectory(Path.Combine("/private/tmp",Guid.NewGuid().ToString())):Directory.CreateTempSubdirectory();
try{
    var db=root.CreateSubdirectory("database").FullName;
    var dir=root.CreateSubdirectory("files").FullName;
    var signature=Path.Combine(db,"local.ndb");
    string marker="KLAR-LAB-ONLY-MARKER-4123456";
    File.WriteAllText(signature,"Klar.Test:0:*:"+Convert.ToHexString(Encoding.ASCII.GetBytes(marker))+"\n");
    var secondDb=Path.Combine(db,"second.ndb");
    File.WriteAllText(secondDb,"Klar.Other:0:*:"+Convert.ToHexString(Encoding.ASCII.GetBytes(marker+"-SECOND"))+"\n");
    for(int i=0;i<6000;i++)File.WriteAllText(Path.Combine(dir,i+".txt"),"Ordinary harmless file for testing "+i);
    var clock=Stopwatch.StartNew();
    var av=new VirusEngine(args[0],db);
    void Check(string expected){
        string result=av.Run(dir);
        Console.WriteLine($"KlarAV ms={clock.ElapsedMilliseconds} {result.Split('\n')[0]}");
        if(!result.Contains(expected)||result.Contains("ufullstendig"))throw new Exception("Unexpected result: "+result);
        clock.Restart();
    }
    Check("6000 skannet • 0 gjenbrukt • 0 funn");
    Check("0 skannet • 6000 gjenbrukt • 0 funn");
    var sample=Path.Combine(dir,"0.txt");
    var saved=File.GetLastWriteTimeUtc(sample);
    File.WriteAllText(sample,marker.PadRight((int)new FileInfo(sample).Length));
    File.SetLastWriteTimeUtc(sample,saved);
    Check("1 skannet • 5999 gjenbrukt • 1 funn");
    Check("1 skannet • 5999 gjenbrukt • 1 funn");
    var batch=av.Run([sample,Path.Combine(dir,"1.txt")],true);
    if(!batch.Contains("1 skannet • 1 gjenbrukt • 1 funn")||!batch.Contains(sample))throw new Exception(batch);
    if(args.Length>1){
        string a=Path.Combine(root.CreateSubdirectory("a").FullName,"data.3mf");
        string b=Path.Combine(root.CreateSubdirectory("b").FullName,"data.3mf");
        File.WriteAllText(a,new string('x',300000));
        File.Copy(a,b);
        var pair=av.Run([a,b],true);
        if(!pair.Contains("1 skannet • 1 gjenbrukt • 0 funn"))throw new Exception(pair);
        File.WriteAllText(b,marker.PadRight(300000));
        pair=av.Run([a,b],true);
        if(!pair.Contains("1 skannet • 1 gjenbrukt • 1 funn")||!pair.Contains(b))throw new Exception(pair);
        Console.WriteLine("OK: same name and length, changed content");
    }
    var zip=Path.Combine(root.FullName,"container.zip");
    using(var archive=System.IO.Compression.ZipFile.Open(zip,System.IO.Compression.ZipArchiveMode.Create)){
        using var writer=new StreamWriter(archive.CreateEntry("nested/test.txt").Open());
        writer.Write(marker);
    }
    for(int i=0;i<2;i++){
        var result=av.Run([zip],true);
        if(!result.Contains("1 skannet • 0 gjenbrukt • 1 funn")||!result.Contains(zip))throw new Exception(result);
    }
    Console.WriteLine("OK: compressed marker detected twice");
    var mixed=av.Run([sample,Path.Combine(root.FullName,"gone.txt")],true);
    if(!mixed.Contains("ufullstendig kontroll") || !mixed.Contains(sample))throw new Exception(mixed);
    Console.WriteLine("OK: incomplete batch preserves detection");
#if KLAR_LIVE_WIRE
    var wire=av.Run([sample,Path.Combine(root.FullName,"gone.txt")],true,true);
    var report=System.Text.Json.JsonSerializer.Deserialize<LiveReport>(wire)??throw new Exception(wire);
    if(report.Outcome(2)!=3 || !report.Findings.Single().Contains(sample))throw new Exception(wire);
    Console.WriteLine("OK: structured live report retains alert and incomplete status");
#endif
    File.AppendAllText(secondDb,"\n");
    Check("RELOAD");
}finally{root.Delete(true);}
