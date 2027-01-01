using System;
using System.IO;
using System.Text;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;

namespace KlarWin;

// Runs only in an isolated child with private stdin/stdout. Rust owns the
// libclamav ABI. A database change ends the worker and drops its entire cache.
[System.Text.Json.Serialization.JsonUnmappedMemberHandlingAttribute(System.Text.Json.Serialization.JsonUnmappedMemberHandling.Disallow)]
internal sealed record LiveReport(int Scanned,int Cached,int Errors,int Links,string[] Findings) {
    internal uint Outcome(int expected){
        if(Scanned<0 || Cached<0 || Errors<0 || Links<0 || Findings==null || Findings.Any(string.IsNullOrWhiteSpace))
            throw new IOException("Ugyldig svar fra ClamAV.");
        return Native.klar_live_outcome((ulong)expected,(ulong)Scanned,(ulong)Cached,(ulong)Errors,(ulong)Links,(ulong)Findings.Length);
    }
    internal string Summary=>$"ClamAV • {Scanned} skannet • {Cached} gjenbrukt • {Findings.Length} funn"+(Links>0?$" • {Links} lenker utelatt":"");
}

internal sealed class VirusEngine {
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    delegate uint Loaded(uint count);
    [DllImport("klar_core")] static extern IntPtr klar_av_open_checked(IntPtr[] api,[MarshalAs(UnmanagedType.LPUTF8Str)]string db,Loaded loaded);
    internal sealed class DatabaseChanged : IOException {}
    (string,long,long,FileAttributes)[] Snapshot() =>
        new DirectoryInfo(db).GetFiles().OrderBy(f=>f.Name,StringComparer.Ordinal)
            .Select(f=>(f.Name,f.Length,f.LastWriteTimeUtc.Ticks,f.Attributes)).ToArray();
    readonly (string,long,long,FileAttributes)[] initial;
    bool stale;
    uint Compiling(uint count){
        // Never let an exception unwind through a Rust/C boundary.
        try{
            if(!initial.SequenceEqual(Snapshot())){stale=true;return 0;}
            Console.Error.WriteLine("KLAR_AV_COMPILING");
            return 1;
        }catch(Exception){stale=true;return 0;}
    }
    [DllImport("klar_core")] static extern int klar_av_file(IntPtr[] api,IntPtr engine,[MarshalAs(UnmanagedType.LPUTF8Str)]string file,out IntPtr virus);
    [DllImport("klar_core")] static extern int klar_av_cache(IntPtr table,byte[] key,int status);
    readonly IntPtr[] api;
    readonly IntPtr engine;
    readonly byte[] table=GC.AllocateArray<byte>(65536*33,pinned:true);
    readonly string db;
    readonly string generation;
    string Stamp(){
        var rows=new DirectoryInfo(db).GetFileSystemInfos().OrderBy(x=>x.Name,StringComparer.Ordinal).ToArray();
        var digests=new byte[rows.Length][];
        void ReadDigest(int i){
            if(rows[i] is not FileInfo f || (f.Attributes&FileAttributes.ReparsePoint)!=0)
                throw new IOException("Ukjent databaseformat.");
            // Hash every byte before and after load. Reuse a large buffer per
            // lane instead of issuing thousands of small digest updates.
            using var stream=new FileStream(f.FullName,FileMode.Open,FileAccess.Read,FileShare.Read,1,FileOptions.SequentialScan);
            using var sha=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
            var buffer=System.Buffers.ArrayPool<byte>.Shared.Rent(262144);
            try{
                int n;
                while((n=stream.Read(buffer))>0)sha.AppendData(buffer,0,n);
                digests[i]=sha.GetHashAndReset();
            }finally{System.Buffers.ArrayPool<byte>.Shared.Return(buffer,clearArray:true);}
        }
        // Overlap independent signature files, never their contribution to
        // the generation digest. Preserve ordinal filename and hash order.
        int lanes=(int)Native.klar_digest_workers((uint)Environment.ProcessorCount,(uint)rows.Length,Antivirus.Pressure());
        if(lanes>1)
            Parallel.For(0,rows.Length,new ParallelOptions{MaxDegreeOfParallelism=lanes},ReadDigest);
        else for(int i=0;i<rows.Length;i++)ReadDigest(i);
        using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        for(int i=0;i<rows.Length;i++){
            hash.AppendData(Encoding.UTF8.GetBytes(rows[i].Name+"\0"));
            hash.AppendData(digests[i]);
        }
        return Convert.ToHexString(hash.GetHashAndReset());
    }
    internal VirusEngine(string library,string database){
        db=database;
        initial=Snapshot();
        // Resolve the DLL while hashing. Both must finish before cl_load.
        var digest=Task.Run(Stamp);
        try {
            var lib=NativeLibrary.Load(library,typeof(VirusEngine).Assembly,
                DllImportSearchPath.UseDllDirectoryForDependencies|DllImportSearchPath.System32);
            string[] names=["cl_init","cl_engine_new","cl_load","cl_engine_compile","cl_retver","cl_engine_set_num","cl_engine_free","cl_scanfile"];
            api=names.Select(n=>NativeLibrary.GetExport(lib,n)).ToArray();
        } finally { generation=digest.GetAwaiter().GetResult(); }
        engine=klar_av_open_checked(api,db,Compiling);
        if(stale)throw new DatabaseChanged();
        if(engine!=IntPtr.Zero && Stamp()!=generation)throw new DatabaseChanged();
        if(engine==IntPtr.Zero)throw new InvalidOperationException("Kontroller ClamAV 1.4/1.5 og virusdatabasen.");
    }
    sealed class CopyState {internal bool Clean;}
    int Check(FileInfo f,List<string> threats,IncrementalHash sha,byte[] buffer,
        System.Collections.Concurrent.ConcurrentDictionary<(string,string),CopyState> copies){
        using var input=new FileStream(f.FullName,FileMode.Open,FileAccess.Read,FileShare.Read,1,FileOptions.SequentialScan);
        if(Native.klar_av_size_allowed((ulong)input.Length)==0)return 2;
        var path=Encoding.UTF8.GetBytes(f.FullName+"\0");
        bool share=input.Length>=262144 && Native.klar_data_copy(path,(nuint)(path.Length-1))!=0;
        if(!share)sha.AppendData(path);
        int read;
        while((read=input.Read(buffer))>0)sha.AppendData(buffer,0,read);
        var key=sha.GetHashAndReset();
        CopyState? state=null;
        if(share){
            state=copies.GetOrAdd((f.Name,Convert.ToHexString(key)),_=>new CopyState());
            sha.AppendData(path);sha.AppendData(key);
            key=sha.GetHashAndReset();
        }
        var cache=Marshal.UnsafeAddrOfPinnedArrayElement(table,0);
        lock(table){if(klar_av_cache(cache,key,-1)==1)return -1;}
        if(state==null)return Inspect();
        lock(state){
            if(state.Clean){
                lock(table)klar_av_cache(cache,key,0);
                return -1;
            }
            int result=Inspect();
            state.Clean=result==0;
            return result;
        }
        int Inspect(){
            int code=klar_av_file(api,engine,f.FullName,out var label);
            if(code==1){
                string name=Marshal.PtrToStringUTF8(label)??"";
                if(name.Length==0)return 2;
                lock(threats)threats.Add(f.FullName+" • "+name);
            }
            if(code==0)lock(table)klar_av_cache(cache,key,0);
            GC.KeepAlive(table);
            return code==1?1:code==0?0:2;
        }
    }
    internal string Run(string root)=>Run([root],false);
    internal string Run(string[] paths,bool filesOnly)=>Run(paths,filesOnly,false);
    internal string Run(string[] paths,bool filesOnly,bool wire){

        if(Stamp()!=generation)return "RELOAD";
        // Startup liveness check has no files or results that can race an
        // update. All real batches still validate before AND after scanning.
        if(filesOnly && paths.Length==0 && wire)return JsonSerializer.Serialize(new LiveReport(0,0,0,0,[]));
        if(filesOnly && paths.Length==0)
            return "ClamAV • 0 skannet • 0 gjenbrukt • 0 funn\n0 hoppet over\n";
        var threats=new List<string>();
        var stack=new Stack<DirectoryInfo>();
        if(!filesOnly)foreach(var root in paths)stack.Push(new DirectoryInfo(root));
        int scanned=0,cached=0,skipped=0,links=0;
        var batch=new List<FileInfo>();
        void Flush(){
            if(batch.Count==0)return;
            int s=scanned,c=cached,e0=skipped,l=links;
            var copies=new System.Collections.Concurrent.ConcurrentDictionary<(string,string),CopyState>();
            ulong largest=0;
            uint[]? order=filesOnly || batch.Count<2 ? null : Native.ScanOrder(batch.Select(Native.ScanCost).ToArray(),out largest);
            int next=-1;
            int lanes=batch.Count==1?1:(int)Native.klar_scan_workers((uint)Environment.ProcessorCount,
                (uint)batch.Count,largest,Antivirus.Pressure(),8);
            void ProcessBatch(int worker){
                using var sha=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
                var buffer=new byte[65536];
                int i;
                while((i=Interlocked.Increment(ref next))<batch.Count){
                    var item=batch[order==null ? i : checked((int)order[i])];
                    try{
                        if((item.Attributes&FileAttributes.ReparsePoint)!=0 && item.LinkTarget!=null){Interlocked.Increment(ref links);continue;}
                        if(!Scan.Safe(item)){Interlocked.Increment(ref skipped);continue;}
                        switch(Check(item,threats,sha,buffer,copies)){
                            case -1:Interlocked.Increment(ref cached);break;
                            case 0:case 1:Interlocked.Increment(ref scanned);break;
                            default:Interlocked.Increment(ref skipped);break;
                        }
                    }catch(Exception e)when(e is IOException or UnauthorizedAccessException){
                        sha.GetHashAndReset();
                        Interlocked.Increment(ref skipped);
                    }
                }
            }
            if(lanes==1)ProcessBatch(0);
            else Parallel.For(0,lanes,ProcessBatch);
            if(Native.klar_batch_complete((uint)batch.Count,(uint)(scanned-s),(uint)(cached-c),(uint)(skipped-e0),(uint)(links-l))==0)
                throw new IOException("Ufullstendig filregnskap i ClamAV.");
            batch.Clear();
        }
        if(filesOnly)foreach(var path in paths)batch.Add(new FileInfo(path));
        while(stack.TryPop(out var dir)){
            try{
                if(dir.LinkTarget!=null){links++;continue;}
                if(!Scan.Safe(dir)){skipped++;continue;}
                foreach(var item in dir.EnumerateFileSystemInfos()){
                    if(item is DirectoryInfo d){stack.Push(d);continue;}
                    batch.Add((FileInfo)item);
                    if(batch.Count==2048)Flush();
                }
            }catch(Exception e)when(e is IOException or UnauthorizedAccessException){skipped++;}
        }
        Flush();
        if(wire){
            if(Stamp()!=generation)return "RELOAD";
            threats.Sort(StringComparer.Ordinal);
            return JsonSerializer.Serialize(new LiveReport(scanned,cached,skipped,links,threats.ToArray()));
        }
        if(filesOnly)skipped=checked((int)Native.klar_live_incomplete((ulong)paths.Length,(ulong)scanned,(ulong)cached,(ulong)skipped,(ulong)links));
        threats.Sort(StringComparer.Ordinal);
        if(Stamp()!=generation)return "RELOAD";
        return $"ClamAV • {scanned} skannet • {cached} gjenbrukt • {threats.Count} funn"+(links>0?$" • {links} lenker utelatt":"")+$"\n{skipped} hoppet over"+(skipped>0?" • ufullstendig kontroll":"")+"\n"+string.Join("\n",threats);
    }
}

internal sealed class Antivirus {
    static readonly Antivirus foreground=new(), background=new();
    static readonly System.Collections.Concurrent.ConcurrentDictionary<Process,Phase> engines=new();
    enum Phase { Loading, Compiling, Ready }
    internal static string LoadStatus=>engines.Values.Contains(Phase.Ready)?"ClamAV • Motor lastet":
        engines.Values.Contains(Phase.Compiling)?"ClamAV • Kompilerer signaturer …":
        engines.IsEmpty?"ClamAV • Motor ikke lastet":"ClamAV • Laster virusdatabase …";
    Process? worker;
    readonly SemaphoreSlim gate=new(1);
    readonly Timer idle;
    long inactiveSince;
    internal static volatile bool Monitoring;
    Antivirus()=>idle=new Timer(_=>CheckIdle());
    void Arm(){
        inactiveSince=Environment.TickCount64;
        idle.Change(TimeSpan.FromMinutes(1),Timeout.InfiniteTimeSpan);
    }
    [StructLayout(LayoutKind.Sequential,Size=64)]
    struct PhysicalMemory { public uint Size,Load; }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref PhysicalMemory memory);
    internal static uint Pressure(){
        if(!OperatingSystem.IsWindows())return 1; // Portable test host.
        var memory=new PhysicalMemory{Size=(uint)Marshal.SizeOf<PhysicalMemory>()};
        return Native.klar_av_windows_pressure(GlobalMemoryStatusEx(ref memory)?memory.Load:uint.MaxValue);
    }
    void CheckIdle(){
        // A simultaneous Prepare may hold the gate briefly without
        // scheduling a new timer. A real scan always re-arms on exit.
        if(!gate.Wait(0)){
            idle.Change(TimeSpan.FromMinutes(1),Timeout.InfiniteTimeSpan);
            return;
        }
        try{
            if(worker==null)return;
            // Sample system load at the decision point. GC snapshots can
            // be stale for an idle application with no recent collections.
            uint pressure=Pressure();
            var age=(ulong)Math.Max(0,Environment.TickCount64-inactiveSince)/1000;
            uint seconds=Native.klar_av_retention(age,pressure,Monitoring?1u:0u,
                ReferenceEquals(this,background)?1u:0u,(uint)engines.Count,
                engines.TryGetValue(worker,out var ready)&&ready==Phase.Ready?1u:0u);
            if(seconds==0)Stop();
            else idle.Change(TimeSpan.FromSeconds(seconds),Timeout.InfiniteTimeSpan);
        }finally{gate.Release();}
    }
    internal static void Serve(){
        try{
            var root=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"ClamAV");
            var dll=new[]{"libclamav.dll","clamav.dll"}.Select(n=>Path.Combine(root,n)).FirstOrDefault(File.Exists);
            var db=Path.Combine(root,"database");
            if(dll==null||!Directory.Exists(db))throw new IOException("Installer ClamAV i Program Files og oppdater database-mappen med FreshClam.");
            var av=new VirusEngine(dll,db);
            Console.Error.WriteLine("KLAR_AV_READY");
            while(Console.ReadLine() is string line){
                var result=line.StartsWith("[",StringComparison.Ordinal)
                    ?av.Run(JsonSerializer.Deserialize<string[]>(line)??throw new IOException(),true,true)
                    :av.Run(JsonSerializer.Deserialize<string>(line)??throw new IOException());
                Console.WriteLine(JsonSerializer.Serialize(result));
                if(result=="RELOAD")return;
            }
        }catch(VirusEngine.DatabaseChanged){
            if(Console.ReadLine()!=null)Console.WriteLine(JsonSerializer.Serialize("RELOAD"));
        }catch(Exception e){Console.WriteLine(JsonSerializer.Serialize("Skanning feilet. "+e.Message));}
    }
    void Stop(){
        try{if(worker is {HasExited:false})worker.Kill();}catch(InvalidOperationException){}
        if(worker!=null)engines.TryRemove(worker,out _);
        worker?.Dispose();worker=null;
    }
    Process Start(){
        if(worker==null||worker.HasExited){
            Stop();
            var config=new ProcessStartInfo(Environment.ProcessPath!,"--klar-av-worker"){
                CreateNoWindow=true,UseShellExecute=false,RedirectStandardInput=true,RedirectStandardOutput=true,RedirectStandardError=true
            };
            config.Environment["CVD_CERTS_DIR"]=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"ClamAV","certs");
            var child=new Process{StartInfo=config,EnableRaisingEvents=true};
            child.Exited+=(sender,args)=>engines.TryRemove(child,out _);
            child.ErrorDataReceived+=(sender,args)=>{
                if(args.Data is not {Length: >0 and <=32} text || !engines.TryGetValue(child,out var phase))return;
                var line=Encoding.UTF8.GetBytes(text);
                var next=(Phase)Native.klar_av_phase((uint)phase,line,(nuint)line.Length);
                if(next!=phase)engines.TryUpdate(child,next,phase);
            };
            worker=child;
            engines[child]=Phase.Loading;
            try{
                if(!child.Start())throw new IOException();
                child.BeginErrorReadLine();
            }catch{Stop();throw;}
        }
        return worker;
    }
    internal static void PrepareOnDemand(){
        if(Native.klar_av_preload(Pressure(),Monitoring?1u:0u)==1)Prepare();
    }
    internal static void Prepare(){
        // Do not wait for, cancel or duplicate an active scan.
        if(!foreground.gate.Wait(0))return;
        try{
            if(foreground.worker is {HasExited:false} || !background.gate.Wait(0))return;
            try{
                if(background.worker is {HasExited:false})return;
                foreground.Start();
                foreground.Arm();
            }finally{background.gate.Release();}
        }catch(Exception ex)when(ex is IOException or InvalidOperationException or System.ComponentModel.Win32Exception){
            foreground.Stop(); // The real request will retry and report any failure.
        }finally{foreground.gate.Release();}
    }
    internal static Task<string> Run(string folder,CancellationToken token)=>foreground.Request(JsonSerializer.Serialize(folder),token);
    static readonly JsonSerializerOptions LiveJson=new(){RespectRequiredConstructorParameters=true};
    internal static async Task<LiveReport> RunFiles(string[] files,CancellationToken token){
        var reply=await background.Request(JsonSerializer.Serialize(files),token);
        if(!reply.StartsWith("{",StringComparison.Ordinal))throw new IOException(reply);
        return JsonSerializer.Deserialize<LiveReport>(reply,LiveJson)??throw new IOException("Tomt svar fra ClamAV.");
    }
    async Task<string> Request(string request,CancellationToken token){
        await gate.WaitAsync(token);
        try{
            idle.Change(Timeout.Infinite,Timeout.Infinite);
            // Transfer an idle background process only. The same worker still
            // verifies database generation and content hashes on every request.
            var donor=ReferenceEquals(this,foreground)?background:foreground;
            if((worker==null||worker.HasExited)&&donor.gate.Wait(0)){
                try{
                    if(donor.worker is {HasExited:false} warm){
                        Stop();
                        donor.idle.Change(Timeout.Infinite,Timeout.Infinite);
                        worker=warm;
                        donor.worker=null;
                    }
                }finally{donor.gate.Release();}
            }
            for(int attempt=0;attempt<2;attempt++){
                var process=Start();
                await process.StandardInput.WriteLineAsync(request);
                var line=await process.StandardOutput.ReadLineAsync(token);
                if(line==null)throw new IOException("ClamAV avsluttet uten resultat.");
                var response=JsonSerializer.Deserialize<string>(line)??throw new IOException();
                if(response!="RELOAD")return response;
                Stop();
            }
            throw new IOException("Virusdatabasen er i endring. Prøv igjen.");
        }catch{Stop();throw;}
        finally{Arm();gate.Release();}
    }
}
