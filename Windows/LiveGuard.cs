using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Forms=System.Windows.Forms;

namespace KlarWin;
public partial class Main {
    [DllImport("klar_core")] static extern uint klar_guard_flags(byte[] path,nuint length);
    static string GuardPath=>Path.Combine(Path.GetDirectoryName(welcomePath)!,"watch-volume");
    CancellationTokenSource? guardJob;
    string guardStatus="Utvidet filkontroll er av";
    void SetGuard(bool enabled){
        guardJob?.Cancel();
        guardJob=null;
        guardStatus="Utvidet filkontroll er av";
        try{
            if(!enabled){File.Delete(GuardPath);return;}
            Directory.CreateDirectory(Path.GetDirectoryName(GuardPath)!);
            File.WriteAllText(GuardPath,"1");
            guardJob=new();
            _=WatchVolumes(guardJob.Token);
        }catch(Exception ex){guardStatus=ex.Message;}
    }
    async Task WatchVolumes(CancellationToken token){
        var watchers=new List<FileSystemWatcher>();
        var pending=new Dictionary<string,long>(StringComparer.OrdinalIgnoreCase);
        string downloads=Downloads().TrimEnd('\\')+"\\";
        int lost=0;
        void Queue(object sender,FileSystemEventArgs e){
            lock(pending){
                if(pending.Count>=4096&&!pending.ContainsKey(e.FullPath)){Interlocked.Exchange(ref lost,1);return;}
                pending[e.FullPath]=Environment.TickCount64;
            }
        }
        try{
            guardStatus="Starter filkontroll …";
            foreach(var drive in DriveInfo.GetDrives()){
                if(drive.DriveType!=DriveType.Fixed||!drive.IsReady)continue;
                var w=new FileSystemWatcher(drive.Name){IncludeSubdirectories=true,InternalBufferSize=65536,
                    NotifyFilter=NotifyFilters.FileName|NotifyFilters.LastWrite|NotifyFilters.Size};
                watchers.Add(w);
                w.Created+=Queue;w.Changed+=Queue;w.Renamed+=Queue;
                w.Error+=(_,_)=>Interlocked.Exchange(ref lost,1);
                w.EnableRaisingEvents=true;
            }
            if(watchers.Count==0)throw new IOException("Ingen tilgjengelige lokale disker");
            var last=await Antivirus.RunFiles([],token);
            bool alerted=false;
            while(!token.IsCancellationRequested){
                if(!last.StartsWith("ClamAV • "))throw new IOException(last);
                guardStatus=lost!=0?"Hendelser tapt. Kjør manuelt søk.":$"Overvåker {watchers.Count} disker • "+last.Split('\n')[0];
                if(lost!=0&&!alerted){tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);alerted=true;}
                await Task.Delay(1200,token);
                var files=await Task.Run(()=>{
                    string[] batch;
                    lock(pending){
                        batch=pending.Where(p=>Environment.TickCount64-p.Value>=2000).Take(48).Select(p=>p.Key).ToArray();
                        foreach(var path in batch)pending.Remove(path);
                    }
                    return batch.Select(path=>{
                        var bytes=Encoding.UTF8.GetBytes(path);
                        return (path,flags:klar_guard_flags(bytes,(nuint)bytes.Length));
                    }).Where(x=>(x.flags!=0||x.path.StartsWith(downloads,StringComparison.OrdinalIgnoreCase))&&File.Exists(x.path)).ToArray();
                },token);
                token.ThrowIfCancellationRequested();
                if(files.Length==0)continue;
                var suspect=files.FirstOrDefault(x=>(x.flags&8)!=0).path;
                if(suspect!=null)tray.ShowBalloonTip(5000,"Klar • Sjekk filnavn",suspect,Forms.ToolTipIcon.Warning);
                last=await Antivirus.RunFiles(files.Select(x=>x.path).ToArray(),token);
                token.ThrowIfCancellationRequested();
                var lines=last.Split('\n',3);
                if(lines.Length==3&&lines[2].Length>0)
                    tray.ShowBalloonTip(10000,"Klar • Mulig skadevare",lines[2][..Math.Min(220,lines[2].Length)],Forms.ToolTipIcon.Warning);
            }
        }catch(Exception ex){
            if(!token.IsCancellationRequested){
                guardStatus="Filkontroll stoppet. "+ex.Message;
                tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);
            }
        }finally{foreach(var w in watchers)w.Dispose();}
    }
}
