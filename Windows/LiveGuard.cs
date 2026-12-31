using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Forms=System.Windows.Forms;

namespace KlarWin;
public partial class Main {

    static string GuardPath=>Path.Combine(Path.GetDirectoryName(welcomePath)!,"watch-volume");
    static string AllPath=>GuardPath+"-all";
    static string ExternalPath=>GuardPath+"-external";
    CancellationTokenSource? guardJob;
    string guardStatus="Utvidet filkontroll er av";
    void SetGuard(bool enabled,bool? all=null,bool? external=null){
        guardJob?.Cancel();
        guardJob=null;defenderStatus="Defender • ukjent";
        guardStatus="Utvidet filkontroll er av";
        try{
            if(!enabled){File.Delete(GuardPath);return;}
            Directory.CreateDirectory(Path.GetDirectoryName(GuardPath)!);
            if(all==true)File.WriteAllText(AllPath,"1");
            if(all==false)File.Delete(AllPath);
            if(external==true)File.WriteAllText(ExternalPath,"1");
            if(external==false)File.Delete(ExternalPath);
            File.WriteAllText(GuardPath,"1");
            guardJob=new();
            _=ObserveDefender(guardJob.Token);
            _=WatchVolumes(guardJob.Token);
        }catch(Exception ex){guardStatus=ex.Message;}
    }
    string defenderStatus="Defender • ukjent";
    async Task ObserveDefender(CancellationToken token){
        string? previous=null;
        try{
            while(!token.IsCancellationRequested){
                string status;
                try {status=await ReadTools(true,token,true);}
                catch(Exception){status="unknown";}
                token.ThrowIfCancellationRequested();
                defenderStatus=status switch{
                    "on"=>"Defender • sanntidsvern på",
                    "off"=>"Defender • sanntidsvern av eller begrenset",
                    _=>"Defender • ukjent status"
                };
                if(status=="off" && previous!="off")
                    tray.ShowBalloonTip(6000,"Klar",defenderStatus+". Sjekk Windows-sikkerhet.",Forms.ToolTipIcon.Warning);
                previous=status;
                await Task.Delay(TimeSpan.FromMinutes(3),token);
            }
        }catch(OperationCanceledException){}
    }
    async Task WatchVolumes(CancellationToken token){
        bool all=File.Exists(AllPath);
        bool external=File.Exists(ExternalPath);
        var watchers=new Dictionary<string,FileSystemWatcher>(StringComparer.OrdinalIgnoreCase);
        var broken=new System.Collections.Concurrent.ConcurrentQueue<FileSystemWatcher>();
        var pending=new Dictionary<string,(long due,uint flags)>(StringComparer.OrdinalIgnoreCase);
        string downloads=Downloads().TrimEnd('\\')+"\\";
        int lost=0;
        void Queue(object sender,FileSystemEventArgs e){
            var flags=Native.GuardFlags(e.FullPath,all||e.FullPath.StartsWith(downloads,StringComparison.OrdinalIgnoreCase));
            if(flags==0)return;
            lock(pending){
                if(pending.Count>=4096&&!pending.ContainsKey(e.FullPath)){Interlocked.Exchange(ref lost,1);return;}
                pending[e.FullPath]=(Environment.TickCount64+Native.klar_guard_delay(flags),flags);
            }
        }
        try{
            guardStatus="Starter filkontroll …";
            long refresh=0;
            uint failures=0;
            int missing=0;
            int pause=350;
            void Refresh(){
                var roots=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
                missing=0;
                foreach(var drive in DriveInfo.GetDrives()){
                    try {
                        if((drive.DriveType==DriveType.Fixed || (external && drive.DriveType==DriveType.Removable)) && drive.IsReady)
                            roots.Add(drive.Name);
                    }catch(Exception ex)when(ex is IOException or UnauthorizedAccessException){missing++;}
                }
                while(broken.TryDequeue(out var failed)){
                    if(watchers.TryGetValue(failed.Path,out var current)&&current==failed){
                        watchers.Remove(failed.Path);
                        failed.Dispose();
                    }
                }
                foreach(var key in watchers.Keys.Where(k=>!roots.Contains(k)).ToArray()){
                    watchers[key].Dispose();watchers.Remove(key);
                }
                foreach(var root in roots){
                    if(watchers.ContainsKey(root))continue;
                    FileSystemWatcher? w=null;
                    try{
                        w=new FileSystemWatcher(root){IncludeSubdirectories=true,InternalBufferSize=65536,
                            NotifyFilter=NotifyFilters.FileName|NotifyFilters.LastWrite|NotifyFilters.Size};
                        w.Created+=Queue;w.Changed+=Queue;w.Renamed+=Queue;
                        w.Error+=(sender,_)=>{Interlocked.Exchange(ref lost,1);broken.Enqueue((FileSystemWatcher)sender!);};
                        w.EnableRaisingEvents=true;
                        watchers.Add(root,w);
                    }catch(Exception ex)when(ex is IOException or UnauthorizedAccessException or ArgumentException){
                        w?.Dispose();missing++;
                    }
                }
                failures=missing>0||watchers.Count==0 ? failures+1:0;
                refresh=Environment.TickCount64+(failures==0?3000L:Native.klar_guard_poll(0,failures));
            }
            Refresh();
            var last=await Antivirus.RunFiles([],token);
            bool alerted=false;
            bool incomplete=false;
            while(!token.IsCancellationRequested){
                if(Environment.TickCount64>=refresh || !broken.IsEmpty)Refresh();
                if(!last.StartsWith("ClamAV • "))throw new IOException(last);
                guardStatus=lost!=0?"Hendelser tapt. Kjør manuelt søk.":$"Overvåker {watchers.Count} disker • "+last.Split('\n')[0];
                if(lost!=0&&!alerted){tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);alerted=true;}
                if(incomplete && lost==0)guardStatus="Ufullstendig filkontroll. Kjør manuelt søk.";
                if(failures!=0)guardStatus+=" • Mangler disktilgang. Prøver på nytt.";
                await Task.Delay(pause,token);
                int taken=0;
                var files=await Task.Run(()=>{
                    (string path,uint flags)[] batch;
                    lock(pending){
                        var now=Environment.TickCount64;
                        if(pending.Count==0)return Array.Empty<(string path,uint flags)>();
                        var snapshot=pending.ToArray();
                        var indices=Native.Due(snapshot.Select(p=>(double)p.Value.due).ToArray(),now);
                        batch=indices.Select(i=>(snapshot[i].Key,snapshot[i].Value.flags)).ToArray();
                        taken=batch.Length;
                        foreach(var file in batch)pending.Remove(file.path);
                    }
                    return batch.Where(x=>{
                        try{return (File.GetAttributes(x.path)&FileAttributes.Directory)==0;}
                        catch(Exception ex)when(ex is FileNotFoundException or DirectoryNotFoundException){return false;}
                        catch(Exception ex)when(ex is IOException or UnauthorizedAccessException){return true;}
                    }).ToArray();
                },token);
                token.ThrowIfCancellationRequested();
                pause=(int)Native.klar_guard_poll((uint)taken,0);
                if(files.Length==0)continue;
                var suspect=files.FirstOrDefault(x=>(x.flags&8)!=0).path;
                if(suspect!=null)tray.ShowBalloonTip(5000,"Klar • Sjekk filnavn",suspect,Forms.ToolTipIcon.Warning);
                last=await Antivirus.RunFiles(files.Select(x=>x.path).ToArray(),token);
                token.ThrowIfCancellationRequested();
                var lines=last.Split('\n',3);
                if(!incomplete && lines.Length>1 && lines[1].Contains("ufullstendig kontroll")){
                    incomplete=true;
                    tray.ShowBalloonTip(5000,"Klar • Ufullstendig kontroll",lines[1],Forms.ToolTipIcon.Warning);
                }
                if(lines.Length==3&&lines[2].Length>0)
                    tray.ShowBalloonTip(10000,"Klar • Mulig skadevare",lines[2][..Math.Min(220,lines[2].Length)],Forms.ToolTipIcon.Warning);
            }
        }catch(Exception ex){
            if(!token.IsCancellationRequested){
                guardStatus="Filkontroll stoppet. "+ex.Message;
                tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);
            }
        }finally{foreach(var w in watchers.Values)w.Dispose();}
    }
}
