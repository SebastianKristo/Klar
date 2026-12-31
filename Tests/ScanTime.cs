using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Diagnostics;
using KlarWin;
var root=OperatingSystem.IsMacOS()?Directory.CreateDirectory(Path.Combine("/private/tmp",Guid.NewGuid().ToString())):Directory.CreateTempSubdirectory();
try {
    for(int i=0;i<6000;i++){
        var dir=Path.Combine(root.FullName,(i/100).ToString());
        if(i%100==0)Directory.CreateDirectory(dir);
        var bytes=new byte[4+i%400];
        BitConverter.TryWriteBytes(bytes.AsSpan(),i%4000);
        File.WriteAllBytes(Path.Combine(dir,i+".txt"),bytes);
    }
    for(int run=1;run<=3;run++){
        var clock=Stopwatch.StartNew();
        var report=Scan.Run(root.FullName,false,CancellationToken.None,_=>{},thumbnail:_=>throw new Exception("unexpected image"));
        clock.Stop();
        var duplicates=report.Items.Count(x=>x.Original!=null);
        long total=report.Items.Where(x=>x.Original==null).Sum(x=>x.Size);
        Console.WriteLine($"ScanTime run={run} ms={clock.ElapsedMilliseconds} count={report.Count} duplicates={duplicates} skipped={report.Skipped} bytes={total}");
        if(report.Count!=6000||duplicates!=2000||report.Skipped!=0||total!=1221000)throw new Exception("Unexpected scan result");
    }
}finally{root.Delete(true);}
