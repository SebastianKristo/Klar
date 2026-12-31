using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Security.Cryptography;

namespace KlarWin;

public sealed record Finding(string Path,long Size,DateTime Modified,string Group,string? Original=null,string? Similar=null) {
    internal bool? ImageCandidate {get;init;}
    public string? Reference=>Original??Similar;
    public string Relation=>Original!=null?"Identisk med "+Original:Similar!=null?"Ligner på "+Similar:"";
    public string Name=>System.IO.Path.GetFileName(Path);
    public string Display=>Scan.Bytes(Size);
    public bool Unchanged(){
        var f=new FileInfo(Path);
        return f.Exists && Scan.Safe(f) && f.Length==Size && f.LastWriteTimeUtc==Modified;
    }
}
public sealed record Report(List<Finding> Items,int Skipped,int Count);
public static class Scan {
    public static string Bytes(long n){
        int i=0;double v=n;
        while(v>=1024 && i<4){i++;v/=1024;}
        return $"{v:0.#} {new[]{"B","KB","MB","GB","TB"}[i]}";
    }
    public static bool Safe(FileSystemInfo f){
        const FileAttributes skip=FileAttributes.ReparsePoint|FileAttributes.System|FileAttributes.Offline;
        if((f.Attributes & skip)!=0)return false;
        for(var d=f is FileInfo file ? file.Directory : (DirectoryInfo?)f; d!=null; d=d.Parent)
            if((d.Attributes & FileAttributes.ReparsePoint)!=0)return false;
        return true;
    }
    static string Digest(Finding f,CancellationToken token,byte[]? workspace=null){
        if(!f.Unchanged())throw new IOException();
        using var stream=new FileStream(f.Path,FileMode.Open,FileAccess.Read,FileShare.Read,1,FileOptions.SequentialScan);
        using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        byte[] buffer=workspace??new byte[131072];
        int read;
        while((read=stream.Read(buffer))!=0){
            token.ThrowIfCancellationRequested();
            hash.AppendData(buffer,0,read);
        }
        return Convert.ToHexString(hash.GetHashAndReset());
    }
    static string Sample(Finding f,CancellationToken token){
        if(Native.klar_offset(f.Size,0)<0)return "";
        if(!f.Unchanged())throw new IOException();
        using var stream=File.OpenRead(f.Path);
        Span<byte> block=stackalloc byte[8192];
        using var hash=IncrementalHash.CreateHash(HashAlgorithmName.SHA256);
        for(int slot=0;slot<3;slot++){
            token.ThrowIfCancellationRequested();
            stream.Position=Native.klar_offset(f.Size,slot);
            stream.ReadExactly(block);
            hash.AppendData(block);
        }
        return Convert.ToHexString(hash.GetHashAndReset());
    }
    public static bool Verified(Finding f,CancellationToken token){
        if(!f.Unchanged())return false;
        if(f.Original==null)return true;
        var original=new FileInfo(f.Original);
        if(!original.Exists||original.Length!=f.Size||!Safe(original))return false;
        return Digest(f,token)==Digest(new Finding(original.FullName,original.Length,original.LastWriteTimeUtc,""),token);
    }
    public static string[] Roots(IEnumerable<string> paths){
        var result=new List<string>();
        foreach(var path in paths.Select(x=>Path.TrimEndingDirectorySeparator(Path.GetFullPath(x))).Distinct(StringComparer.OrdinalIgnoreCase).OrderBy(x=>x.Length)){
            if(!result.Any(parent=>path.StartsWith(Path.EndsInDirectorySeparator(parent)?parent:parent+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)))result.Add(path);
        }
        return result.ToArray();
    }
    internal static bool PhotoType(Finding f)=>f.ImageCandidate??((Native.Flags(f.Path,f.Size,0)&8)!=0);
    static int ComparePhotos(List<Finding> files,Func<Finding,byte[]?> thumbnail,CancellationToken token,Action<int,int>? progress){
        var exact=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach(var f in files)if(f.Original!=null){exact.Add(f.Original);exact.Add(f.Path);}
        var images=files.Where(f=>f.Size>0&&!exact.Contains(f.Path)&&PhotoType(f)).ToArray();
        if(images.Length<2)return 0;
        var index=new Native.PhotoIndex(images.Length);
        int skipped=0;
        for(int i=0;i<images.Length;i++){
            token.ThrowIfCancellationRequested();
            if(i%20==0)progress?.Invoke(i,images.Length);
            var f=images[i];
            byte[]? pixels;
            try{pixels=f.Unchanged()?thumbnail(f):null;}
            catch(Exception e)when(e is IOException or UnauthorizedAccessException or InvalidOperationException or NotSupportedException or ArgumentException or FormatException or System.Runtime.InteropServices.COMException){skipped++;continue;}
            if(pixels?.Length!=72){skipped++;continue;}
            int best=index.Match(pixels,i);
            if(best>=0)files.Add(f with{Group="Lignende bilder",Similar=images[best].Path});
        }
        progress?.Invoke(images.Length,images.Length);
        return skipped;
    }
    public static Report Run(string root,bool tempOnly,CancellationToken token,Action<int> progress,bool sizesOnly=false,string[]? additional=null,Action<int,int>? comparing=null,Func<Finding,byte[]?>? thumbnail=null,Action<int,int>? photoProgress=null){
        token.ThrowIfCancellationRequested();
        var now=DateTime.UtcNow;
        var cutoff=now.AddDays(-7);
        var stack=new Stack<DirectoryInfo>(Roots(new[]{root}.Concat(additional??[])).Select(x=>new DirectoryInfo(x)));
        var files=new List<Finding>();int skipped=0,count=0;
        while(stack.TryPop(out var dir)){
            token.ThrowIfCancellationRequested();
            try{
                if(!Safe(dir)){skipped++;continue;}
                foreach(var item in dir.EnumerateFileSystemInfos()){
                    token.ThrowIfCancellationRequested();
                    try{
                        if(!Safe(item)){skipped++;continue;}
                        if(item is DirectoryInfo sub){stack.Push(sub);continue;}
                        var f=(FileInfo)item;
                        if(++count%100==0)progress(count);
                        var date=f.LastWriteTimeUtc;
                        if(tempOnly && date>cutoff)continue;
                        int flags=Native.Flags(f.FullName,f.Length,(now-date).TotalSeconds);
                        var group=tempOnly?"Eldre midlertidige filer":Native.Label(flags);
                        files.Add(new Finding(f.FullName,f.Length,date,group){ImageCandidate=(flags&8)!=0});
                    }catch(Exception e)when(e is IOException or UnauthorizedAccessException){skipped++;}
                }
            }catch(Exception e)when(e is IOException or UnauthorizedAccessException){skipped++;}
        }
        if(!tempOnly&&!sizesOnly){
            progress(count);
            int processed=0;
            var groups=Native.Groups(files).ToArray();
            int candidatesCount=groups.Sum(g=>g.Count);
            comparing?.Invoke(0,candidatesCount);
            // Keep input immutable while workers read it. Merge in stable group
            // order so scheduling never decides which file is the original.
            var copies=new List<Finding>?[groups.Length];
            var gate=new object();
            var options=new ParallelOptions { CancellationToken=token,
                MaxDegreeOfParallelism=candidatesCount<64?1:Math.Min(3,Environment.ProcessorCount) };
            Parallel.For<byte[]?>(0,groups.Length,options,()=>null,(index,_,workspace)=>{
                var batch=groups[index];
                int missed=0;
                var candidates=new Dictionary<string,List<Finding>>();
                foreach(var id in batch){
                    token.ThrowIfCancellationRequested();
                    var f=files[id];
                    try {
                        string sample=Sample(f,token);
                        if(!candidates.TryGetValue(sample,out var list))candidates.Add(sample,list=new());
                        list.Add(f);
                    }catch(Exception e)when(e is IOException or UnauthorizedAccessException){missed++;}
                }
                var seen=new Dictionary<string,string>();
                foreach(var f in candidates.Values.Where(g=>g.Count>1).SelectMany(g=>g).OrderBy(x=>x.Path,StringComparer.Ordinal)){
                    token.ThrowIfCancellationRequested();
                    try{
                        string hash=Digest(f,token,workspace??=new byte[131072]);
                        if(seen.TryGetValue(hash,out var first))(copies[index]??=new()).Add(f with{Group="Duplikater",Original=first});
                        else seen[hash]=f.Path;
                    }catch(Exception e)when(e is IOException or UnauthorizedAccessException){missed++;}
                }
                lock(gate){
                    skipped+=missed;
                    processed+=batch.Count;
                    if(processed%100<batch.Count||processed==candidatesCount)comparing?.Invoke(processed,candidatesCount);
                }
                return workspace;
            },_=>{});
            foreach(var list in copies)if(list!=null)files.AddRange(list);
            if(thumbnail!=null)skipped+=ComparePhotos(files,thumbnail,token,photoProgress);
        }
        token.ThrowIfCancellationRequested();
        return new Report(files.OrderByDescending(f=>f.Size).ToList(),skipped,count);
    }
}
