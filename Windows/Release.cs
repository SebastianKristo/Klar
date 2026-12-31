using System;
using System.IO;
using System.IO.Compression;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Threading.Tasks;

namespace KlarWin;
record KlarRelease(string platform,string version,string sha256,string signature) {
    const string Key="MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAED/r8TsPZ2SyBjkkJ/DRSVvGClYD6IoYXQA8e2YO7oe/fIvMiyJ3RGpD1Wqk4tOzRwNCzKYNae9rTs0ImUXa3zw==";
    const string Name="Klar-Windows-x64";
    static readonly HttpClient Client=new(new HttpClientHandler{AllowAutoRedirect=true,MaxAutomaticRedirections=5}){Timeout=TimeSpan.FromMinutes(15),MaxResponseContentBufferSize=300_000_000};
    public static KlarRelease Validate(byte[] bytes){
        var r=JsonSerializer.Deserialize<KlarRelease>(bytes);
        using var signer=ECDsa.Create();
        signer.ImportSubjectPublicKeyInfo(Convert.FromBase64String(Key),out _);
        if(r==null || r.platform!=Name || !Version.TryParse(r.version,out var v) || v.Build<0 || v.Revision!=-1 ||
           !signer.VerifyData(Encoding.UTF8.GetBytes($"{Name}\n{r.version}\n{r.sha256}"),
                Convert.FromBase64String(r.signature),HashAlgorithmName.SHA256,DSASignatureFormat.Rfc3279DerSequence))
            throw new InvalidDataException("Ugyldig oppdateringssignatur.");
        return r;
    }
    static async Task<byte[]> Download(string url,string suffix){
        using var limit=new System.Threading.CancellationTokenSource(
            suffix==".json" ? TimeSpan.FromSeconds(40) : TimeSpan.FromMinutes(15));
        return await Client.GetByteArrayAsync(url,limit.Token).ConfigureAwait(false);
    }
    static Task<byte[]> Read(string source,string suffix){
        if(Uri.TryCreate(source,UriKind.Absolute,out var uri) && uri.Scheme=="https")
            return Download(source.TrimEnd('/')+"/"+Name+suffix,suffix);
        if(!Path.IsPathFullyQualified(source)) throw new IOException("Velg en mappe eller skriv inn en HTTPS-adresse.");
        return File.ReadAllBytesAsync(Path.Combine(source,Name+suffix));
    }
    public static async Task<KlarRelease> Check(string source)=>Validate(await Read(source,".json"));
    public async Task Stage(string source,string directory){
        var bytes=await Read(source,".zip").ConfigureAwait(false);
        if(!string.Equals(Convert.ToHexString(SHA256.HashData(bytes)),sha256,StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("Pakken stemmer ikke med signaturen.");
        using var zip=new ZipArchive(new MemoryStream(bytes));
        Directory.CreateDirectory(directory);
        foreach(var name in new[]{"Klar.exe","klar_core.dll"}){
            var entry=zip.GetEntry(name) ?? throw new InvalidDataException("Ufullstendig Klar-pakke.");
            entry.ExtractToFile(Path.Combine(directory,name));
        }
        using var marker=new StreamReader((zip.GetEntry("Klar.version") ??
            throw new InvalidDataException("Mangler versjonsnummer.")).Open());
        if(marker.ReadToEnd().Trim()!=version)
            throw new InvalidDataException("Feil versjon i pakken.");
    }
}
