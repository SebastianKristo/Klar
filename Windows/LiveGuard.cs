using System;
using System.Collections.Generic;
using System.IO;
using System.Diagnostics.Eventing.Reader;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using Forms=System.Windows.Forms;

namespace KlarWin;
public partial class Main {

    internal static string GuardPath=>Path.Combine(Path.GetDirectoryName(welcomePath)!,"watch-volume");
    static string AllPath=>GuardPath+"-all";
    static string ExternalPath=>GuardPath+"-external";
    readonly CancellationTokenSource defenderLifetime=new();
    CancellationTokenSource? guardJob;
    string guardStatus="Utvidet filkontroll er av";
    void SetGuard(bool enabled,bool? all=null,bool? external=null){
        Antivirus.Monitoring=false;
        guardJob?.Cancel();
        guardJob=null;
        guardStatus="Utvidet filkontroll er av";
        try{
            if(!enabled){File.Delete(GuardPath);return;}
            Directory.CreateDirectory(Path.GetDirectoryName(GuardPath)!);
            if(all==true)File.WriteAllText(AllPath,"1");
            if(all==false)File.Delete(AllPath);
            if(external==true)File.WriteAllText(ExternalPath,"1");
            if(external==false)File.Delete(ExternalPath);
            File.WriteAllText(GuardPath,"1");
            Antivirus.Monitoring=true;
            _=Task.Run(Antivirus.Prepare);
            guardJob=new();
            _=WatchVolumes(guardJob.Token);
        }catch(Exception ex){guardStatus=ex.Message;}
    }
    string defenderStatus="Defender • ukjent";
    string defenderEvent="Venter på Defender-loggen …";
    EventLogWatcher? ObserveDetections(CancellationToken token){
        EventLogWatcher? watcher=null;
        try{
            var query=new EventLogQuery(@"Microsoft-Windows-Windows Defender/Operational",PathType.LogName,
                "*[System[(EventID=1116 or EventID=1117 or EventID=1118 or EventID=1119 or EventID=1121 or EventID=1122 or EventID=1129)]]");
            watcher=new EventLogWatcher(query);
            watcher.EventRecordWritten+=(_,e)=>{
                using var record=e.EventRecord;
                if(token.IsCancellationRequested)return;
                uint kind=record==null?0:Native.klar_defender_event((uint)record.Id);
                Dispatcher.InvokeAsync(()=>{
                    if(token.IsCancellationRequested)return;
                    defenderEvent=kind switch {
                        1=>"Defender registrerte et funn. Se beskyttelsesloggen.",
                        2=>"Defender utførte et tiltak. Se beskyttelsesloggen.",
                        3=>"Et Defender-tiltak mislyktes. Sjekk Windows-sikkerhet.",
                        4=>"En sikkerhetsregel i Defender blokkerte en handling.",
                        5=>"Defender logget en regelhendelse uten blokkering.",
                        6=>"En bruker overstyrte en advarsel fra Defender.",
                        _=>"Defender-loggen er utilgjengelig."
                    };
                    if(kind is 1 or 3 or 4 or 6)tray.ShowBalloonTip(6000,"Klar",defenderEvent,Forms.ToolTipIcon.Warning);
                });
            };
            watcher.Enabled=true;
            defenderEvent="Lytter etter nye Defender-hendelser.";
            return watcher;
        }catch(Exception ex)when(ex is EventLogException or UnauthorizedAccessException or System.Security.SecurityException){
            watcher?.Dispose();
            defenderEvent="Defender-loggen er utilgjengelig.";
            return null;
        }
    }
    async Task ObserveDefender(CancellationToken token){
        using var events=ObserveDetections(token);
        uint? previous=null;
        try{
            while(!token.IsCancellationRequested){
                uint status;
                try {status=Native.DefenderState(await ReadTools(true,token,true));}
                catch(Exception){status=0;}
                token.ThrowIfCancellationRequested();
                defenderStatus=status switch{
                    1=>"Defender • sanntidsvern på",
                    2=>"Defender • sanntidsvern av eller begrenset",
                    _=>"Defender • ukjent status"
                };
                if(status==2 && previous!=2)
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
        var pending=new Dictionary<string,(long due,uint flags,ulong first)>(StringComparer.OrdinalIgnoreCase);
        string downloads=Downloads().TrimEnd('\\')+"\\";
        int lost=0;
        // Capacity one coalesces bursts. Watcher callbacks can outlive Dispose.
        var wake=new SemaphoreSlim(0,1);
        void Signal(){
            lock(pending){if(wake.CurrentCount==0)wake.Release();}
        }
        void Queue(object sender,FileSystemEventArgs e)=>Add(e.FullPath,e.ChangeType is WatcherChangeTypes.Created or WatcherChangeTypes.Renamed);
        void Add(string path,bool arrival){
            var flags=Native.GuardFlags(path,all||path.StartsWith(downloads,StringComparison.OrdinalIgnoreCase));
            if(flags==0 && arrival)flags=Native.GuardFlags(path,false,true);
            if(flags==0)return;
            lock(pending){
                var now=(ulong)Environment.TickCount64;
                bool existing=pending.TryGetValue(path,out var old);
                if(pending.Count>=4096&&!existing){Interlocked.Exchange(ref lost,1);return;}
                if(pending.Count==0)Signal();
                ulong first=existing?old.first:now;
                pending[path]=((long)Native.klar_guard_deadline(first,now,Native.klar_guard_delay(flags)),flags,first);
            }
        }
        try{
            guardStatus="Starter filkontroll …";
            long refresh=0;
            uint failures=0;
            int missing=0;
            uint previousBatch=0;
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
                            NotifyFilter=NotifyFilters.DirectoryName|NotifyFilters.FileName|NotifyFilters.LastWrite|NotifyFilters.Size};
                        w.Created+=Queue;w.Changed+=Queue;w.Renamed+=Queue;
                        w.Error+=(sender,_)=>{Interlocked.Exchange(ref lost,1);broken.Enqueue((FileSystemWatcher)sender!);Signal();};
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
            async Task<(LiveReport report,uint flags)> Inspect(string[] paths){
                uint retries=0;
                while(true){
                    token.ThrowIfCancellationRequested();
                    try {
                        var reply=await Antivirus.RunFiles(paths,token);
                        var flags=reply.Outcome(paths.Length);
                        if(paths.Length==0 && flags!=0)throw new IOException("Ugyldig oppstartssvar fra ClamAV.");
                        return (reply,flags);
                    }catch(Exception ex)when(ex is IOException or InvalidOperationException or System.ComponentModel.Win32Exception or System.Text.Json.JsonException){
                        token.ThrowIfCancellationRequested();
                        guardStatus="ClamAV utilgjengelig. Prøver på nytt. "+ex.Message;
                        if(retries==0)tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);
                        await Task.Delay((int)Native.klar_guard_poll(0,++retries),token);
                    }
                }
            }
            var last=await Inspect([]);
            bool alerted=false;
            bool incomplete=false;
            while(!token.IsCancellationRequested){
                if(Environment.TickCount64>=refresh || !broken.IsEmpty)Refresh();
                guardStatus=lost!=0?"Hendelser tapt. Kjør manuelt søk.":$"Overvåker {watchers.Count} disker • "+last.report.Summary;
                if(lost!=0&&!alerted){tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);alerted=true;}
                if(incomplete && lost==0)guardStatus="Ufullstendig filkontroll. Kjør manuelt søk.";
                if(failures!=0)guardStatus+=" • Mangler disktilgang. Prøver på nytt.";
                int pause;
                lock(pending){
                    long now=Environment.TickCount64;
                    var due=pending.Count==0?0:Math.Max(0,pending.Values.Min(p=>p.due)-now);
                    pause=(int)Native.klar_guard_wait(previousBatch,0,(uint)pending.Count,(ulong)due);
                }
                if(pause==0){
                    await wake.WaitAsync((int)Math.Clamp(refresh-Environment.TickCount64,1,3000),token);
                    continue;
                }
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
                        try{
                            if((File.GetAttributes(x.path)&FileAttributes.Directory)==0)return x.flags!=32;
                            var dir=new DirectoryInfo(x.path);
                            if(!Scan.Safe(dir))return false;
                            foreach(var child in dir.EnumerateFileSystemInfos()){
                                token.ThrowIfCancellationRequested();
                                Add(child.FullName,child is DirectoryInfo);
                            }
                            return false;
                        }
                        catch(Exception ex)when(ex is FileNotFoundException or DirectoryNotFoundException){return false;}
                        catch(Exception ex)when(ex is IOException or UnauthorizedAccessException){Interlocked.Exchange(ref lost,1);return false;}
                    }).ToArray();
                },token);
                token.ThrowIfCancellationRequested();
                previousBatch=(uint)taken;
                if(files.Length==0)continue;
                var suspect=files.FirstOrDefault(x=>(x.flags&8)!=0).path;
                if(suspect!=null)tray.ShowBalloonTip(5000,"Klar • Sjekk filnavn",suspect,Forms.ToolTipIcon.Warning);
                last=await Inspect(files.Select(x=>x.path).ToArray());
                token.ThrowIfCancellationRequested();
                if((last.flags&2)!=0){
                    if(!incomplete)tray.ShowBalloonTip(5000,"Klar • Ufullstendig kontroll",
                        "En eller flere filer kunne ikke bekreftes. Kjør manuelt søk.",Forms.ToolTipIcon.Warning);
                    incomplete=true;
                }
                if((last.flags&1)!=0){
                    var details=string.Join("\n",last.report.Findings);
                    tray.ShowBalloonTip(10000,"Klar • Mulig skadevare",details[..Math.Min(220,details.Length)],Forms.ToolTipIcon.Warning);
                }
            }
        }catch(Exception ex){
            if(!token.IsCancellationRequested){
                guardStatus="Filkontroll stoppet. "+ex.Message;
                tray.ShowBalloonTip(5000,"Klar",guardStatus,Forms.ToolTipIcon.Warning);
            }
        }finally{foreach(var w in watchers.Values)w.Dispose();}
    }
}
