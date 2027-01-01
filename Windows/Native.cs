using System;
using System.Runtime.InteropServices;
using System.IO;
using System.Linq;
using System.Collections.Generic;

namespace KlarWin;
internal static class Native {
    [DllImport(Core)] internal static extern uint klar_av_preload(uint pressure,uint monitoring);
    [DllImport(Core)] internal static extern uint klar_av_phase(uint current,byte[] line,nuint length);
    [DllImport(Core)] internal static extern uint klar_defender_event(uint id);
    [DllImport(Core)] static extern uint klar_defender_state(byte[] bits,nuint length);
    internal static uint DefenderState(string fields){
        var raw=System.Text.Encoding.ASCII.GetBytes(fields);
        return klar_defender_state(raw,(nuint)raw.Length);
    }
    [DllImport(Core)] internal static extern uint klar_live_outcome(ulong expected,ulong scanned,ulong reused,ulong errors,ulong links,ulong findings);
    [DllImport(Core)] internal static extern ulong klar_live_incomplete(ulong expected,ulong scanned,ulong reused,ulong errors,ulong links);
    [DllImport(Core)] internal static extern uint klar_av_limit_workers(uint requested,uint pressure);
    [DllImport(Core)] internal static extern uint klar_av_retention(ulong age,uint pressure,uint monitoring,uint live,uint workers,uint ready);
    [DllImport(Core)] internal static extern uint klar_av_windows_pressure(uint load);
    [DllImport(Core)] internal static extern uint klar_av_idle_seconds(ulong age,uint pressure,uint enabled);
    [DllImport(Core)] static extern nuint klar_due_batch(double[] deadlines,nuint n,double now,[Out] uint[] result,nuint capacity);
    [DllImport(Core)] internal static extern uint klar_av_size_allowed(ulong size);
    [DllImport(Core)] internal static extern uint klar_batch_complete(uint expected,uint scanned,uint reused,uint errors,uint links);
    [DllImport(Core)] internal static extern uint klar_digest_workers(uint cores,uint files,uint pressure);
    [DllImport(Core)] internal static extern uint klar_scan_workers(uint cores,uint files,ulong largest,uint pressure,uint ceiling);
    [DllImport(Core)] internal static extern uint klar_batch_workers(uint cores,uint files,ulong largestCost);
    [DllImport(Core)] static extern ulong klar_scan_cost(byte[] name,nuint length,ulong bytes);
    internal static uint[] Due(double[] deadlines,long now){
        if(deadlines.Length==0)return Array.Empty<uint>();
        var result=new uint[48];
        int count=(int)klar_due_batch(deadlines,(nuint)deadlines.Length,now,result,48);
        return result[..count];
    }
    [DllImport(Core)] static extern uint klar_scan_order(ulong[] costs,[Out] uint[] order,nuint count,out ulong largest);
    internal static uint[] ScanOrder(ulong[] costs,out ulong largest){
        var order=new uint[costs.Length];
        if(klar_scan_order(costs,order,(nuint)costs.Length,out largest)!=1)
            throw new IOException("Ugyldig arbeidsliste for ClamAV.");
        return order;
    }
    internal static ulong ScanCost(FileInfo file){
        try{
            if((file.Attributes & FileAttributes.ReparsePoint)!=0)return 0;
            var length=(ulong)file.Length;
            if(length<65536)return length;
            var bytes=System.Text.Encoding.UTF8.GetBytes(file.Name);
            return klar_scan_cost(bytes,(nuint)bytes.Length,length);
        }catch(Exception e)when(e is IOException or UnauthorizedAccessException){return 0;}
    }
    [DllImport(Core)] internal static extern uint klar_data_copy(byte[] path,nuint length);
    [DllImport(Core)] internal static extern uint klar_av_parallelism(uint cores,uint files);
    [DllImport(Core)] internal static extern uint klar_guard_delay(uint flags);
    [DllImport(Core)] internal static extern uint klar_guard_wait(uint batch,uint failures,uint pending,ulong due);
    [DllImport(Core)] internal static extern uint klar_guard_poll(uint batch,uint failures);
    [DllImport(Core)] internal static extern ulong klar_guard_deadline(ulong first,ulong now,uint delay);
    [DllImport(Core)] static extern uint klar_guard_entry(byte[] path,nuint length,uint regular,uint directory);
    internal static uint GuardFlags(string path,bool all=false,bool directory=false){
        var bytes=System.Text.Encoding.UTF8.GetBytes(path);
        return klar_guard_entry(bytes,(nuint)bytes.Length,all?1u:0u,directory?1u:0u);
    }
    [DllImport(Core)] internal static extern double klar_process_cpu(ulong before,ulong after,double dt,double hz,uint cores);
    [DllImport(Core)] static extern nuint klar_leaders(double[] scores,nuint n,[Out] uint[] ids,nuint capacity);
    internal static IEnumerable<int> Leaders(double[] scores){
        var ids=new uint[5];
        var n=klar_leaders(scores,(nuint)scores.Length,ids,5);
        return ids.Take((int)n).Select(id=>(int)id);
    }
    [DllImport(Core)] static extern long klar_version_key(byte[] bytes,nuint len);
    internal static long VersionKey(string? version){
        if(string.IsNullOrEmpty(version))return -1;
        var b=System.Text.Encoding.UTF8.GetBytes(version);
        return klar_version_key(b,(nuint)b.Length);
    }
    [DllImport(Core)] internal static extern int klar_health(double cpu,double ram,double disk,uint thermal);
    [DllImport(Core)] static extern nuint klar_plot(double[] values,nuint count,double limit,[Out] double[] output,nuint size);
    internal static double[] Plot(IEnumerable<double> series,double limit=100){
        var input=series.TakeLast(40).ToArray();
        if(input.Length==0)return Array.Empty<double>();
        var output=new double[(input.Length-1)*4+1];
        var count=klar_plot(input,(nuint)input.Length,limit,output,(nuint)output.Length);
        return count==(nuint)output.Length ? output : Array.Empty<double>();
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct MemoryChange { public long Before,After,Delta; }
    [DllImport(Core)] static extern int klar_memory_change(long[] samples,long total,out MemoryChange change);
    internal static MemoryChange? Measure(long[] samples,long total){
        if(samples.Length!=6)return null;
        return klar_memory_change(samples,total,out var measurement)==1?measurement:null;
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct Series {
        public double Mean,Peak,Recent;
        public uint Valid,Consecutive;
    }
    [DllImport(Core)] static extern void klar_series(double[] values,nuint count,nuint range,out Series result);
    internal static Series Summary(IEnumerable<double> values,int range=40){
        var samples=values.TakeLast(40).ToArray();
        klar_series(samples,(nuint)samples.Length,(nuint)range,out var result);
        return result;
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct Capacity {
        public long Total,Free,Used,First,Minimum,Maximum,Change,Deficit;
        public double Fraction;
    }
    [DllImport(Core)] internal static extern void klar_capacity(ref Capacity disk,long free,long total);
    [StructLayout(LayoutKind.Sequential)]
    internal struct Meter { public long Total,Peak,Pending,Rate; }
    [DllImport(Core)] internal static extern void klar_delta(ref Meter m,ulong previous,ulong current);
    [DllImport(Core)] internal static extern void klar_tick(ref Meter m,double seconds);
    [StructLayout(LayoutKind.Sequential)]
    struct PhotoNode { public ulong Hash; public uint Tone,A,B,C,D,E; }
    [DllImport(Core)] static extern int klar_match_photo(byte[] pixels,ref uint heads,nuint buckets,ref PhotoNode nodes,nuint count,nuint index);
    internal sealed class PhotoIndex(int count){
        readonly uint[] heads=new uint[5*8192];
        readonly PhotoNode[] nodes=new PhotoNode[count];
        int next;
        public int Match(byte[] pixels,int index){
            if(pixels.Length!=72||index<next||index>=nodes.Length)throw new ArgumentException();
            next=index+1;
            return klar_match_photo(pixels,ref heads[0],(nuint)heads.Length,ref nodes[0],(nuint)nodes.Length,(nuint)index);
        }
    }
    [DllImport(Core)] static extern int klar_badge([Out] byte[] target,nuint length,nuint edge,uint color,uint shape);
    [DllImport(Core)] internal static extern uint klar_gauge(double value,uint kind);
    internal static byte[] Badge(uint color,uint shape){
        byte[] data=new byte[128*128*4];
        if(klar_badge(data,(nuint)data.Length,128,color,shape)!=1)throw new InvalidOperationException("Kunne ikke tegne ikon.");
        return data;
    }
    const string Core="klar_core";
    [DllImport(Core)] static extern nuint klar_groups(long[] sizes,nuint count,[Out] int[] order,[Out] int[] scratch);
    [DllImport(Core,CharSet=CharSet.Unicode,ExactSpelling=true)] static extern int klar_win_flags(string ext,nuint length,long size,double age);
    static readonly string[] labels=["Andre filer","Store filer","Gamle filer","Lokale KI-modeller","Installasjonsfiler"];
    internal static int Flags(string path,long size,double age){
        var ext=System.IO.Path.GetExtension(path).TrimStart('.');
        return klar_win_flags(ext,(nuint)ext.Length,size,age);
    }
    internal static string Label(int flags)=>labels[flags & 7];
    internal static IEnumerable<ArraySegment<int>> Groups(List<Finding> files){
        var sizes=files.Select(f=>f.Size).ToArray();
        var order=new int[sizes.Length];
        var n=(int)klar_groups(sizes,(nuint)sizes.Length,order,new int[sizes.Length]);
        for(int i=0;i<n;){
            int start=i++;
            while(i<n&&sizes[order[start]]==sizes[order[i]])i++;
            yield return new ArraySegment<int>(order,start,i-start);
        }
    }
    [StructLayout(LayoutKind.Sequential)]
    internal struct Disc {public double X,Y,R;}
    [DllImport(Core)] internal static extern int klar_advice(long free,long total,double memory,double cpu,uint samples,int battery,int thermal);
    [DllImport(Core)] internal static extern long klar_rate(ulong previous,ulong now,double seconds);
    [DllImport(Core)] internal static extern long klar_offset(long bytes,int slot);
    [DllImport(Core)][return:MarshalAs(UnmanagedType.I1)]
    internal static extern bool klar_cpu(ulong[] before,ulong[] after,[Out] double[] result);
    [DllImport(Core)][return:MarshalAs(UnmanagedType.I1)]
    static extern bool klar_discs(long[] sizes,nuint count,int focus,[Out] Disc[] discs);
    internal static Disc[] Layout(long[] sizes,int focus){
        var result=new Disc[sizes.Length];
        if(sizes.Length>0 && !klar_discs(sizes,(nuint)sizes.Length,focus,result))throw new ArgumentException();
        return result;
    }
}
internal record Node(string Path,long Bytes,bool Folder);
internal static class LensData {
    internal static List<Node> Children(IEnumerable<Finding> files,string root){
        var groups=new Dictionary<string,Node>(StringComparer.OrdinalIgnoreCase);
        var prefix=Path.TrimEndingDirectorySeparator(root);
        if(!Path.EndsInDirectorySeparator(prefix))prefix+=Path.DirectorySeparatorChar;
        foreach(var f in files){
            if(f.Reference!=null || !f.Path.StartsWith(prefix,StringComparison.OrdinalIgnoreCase))continue;
            int split=f.Path.IndexOf(Path.DirectorySeparatorChar,prefix.Length);
            var key=split<0?f.Path:f.Path[..split];
            groups[key]=new Node(key,(groups.GetValueOrDefault(key)?.Bytes??0)+f.Size,split>=0);
        }
        return groups.Values.OrderByDescending(x=>x.Bytes).ThenBy(x=>x.Path).ToList();
    }
}
