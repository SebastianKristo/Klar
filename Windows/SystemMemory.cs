using System;
using System.ComponentModel;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows;
using System.Runtime.InteropServices;

namespace KlarWin;
public partial class Main {
    string lastResult="Systemets filbuffer i RAM. Ingen apper lukkes.";
    static async Task<long> SampleMemory(long[] samples,int offset){
        long total=0;
        for(int i=0;i<3;i++){
            var mem=new Memory{Length=(uint)Marshal.SizeOf<Memory>()};
            bool ok=GlobalMemoryStatusEx(ref mem);
            samples[offset+i]=ok?(long)mem.Free:-1;
            total=(long)mem.Total;
            await Task.Delay(85);
        }
        return total;
    }
    static async Task<int> FlushCache(){
        // Elevate only the bundled, fixed-function helper. It takes no arguments.
        using var embedded=Assembly.GetExecutingAssembly().GetManifestResourceStream("KlarMemory.exe")??throw new IOException();
        string path=Path.Combine(Path.GetTempPath(),"KlarMemory-"+Guid.NewGuid().ToString("N")+".exe");
        using(var target=new FileStream(path,FileMode.CreateNew,FileAccess.Write,FileShare.None))await embedded.CopyToAsync(target);
        try{
            using var locked=File.Open(path,FileMode.Open,FileAccess.Read,FileShare.Read);
            embedded.Position=0;
            if(locked.Length!=embedded.Length)throw new IOException();
            for(long i=0;i<embedded.Length;i++)if(locked.ReadByte()!=embedded.ReadByte())throw new IOException();
            using var task=Process.Start(new ProcessStartInfo(path){UseShellExecute=true,Verb="runas",WorkingDirectory=Environment.SystemDirectory})??throw new IOException();
            await task.WaitForExitAsync();
            return task.ExitCode;
        }finally{
            try{File.Delete(path);}catch(IOException){}catch(UnauthorizedAccessException){}
        }
    }
    async void SystemMemory(object sender,RoutedEventArgs e){
        if(optimizing)return;
        panel?.Close();
        if(MessageBox.Show("Tømme Windows sin filbuffer i RAM? Ingen apper lukkes. Filer kan åpne tregere etterpå. Windows ber om administratorgodkjenning.","Klar",MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No)!=MessageBoxResult.Yes)return;
        optimizing=true;
        lastResult="Ber Windows om å frigjøre minne …";
        try{
            long[] samples=new long[6];
            await SampleMemory(samples,0);
            int code=await FlushCache();
            if(code!=0)lastResult=code==2?"Windows ga ikke nødvendig tillatelse.":"Windows kunne ikke tømme filbufferen.";
            else{
                await Task.Delay(300);
                long total=await SampleMemory(samples,3);
                var measured=Native.Measure(samples,total);
                lastResult=measured is {} m?$"Tilgjengelig RAM {Scan.Bytes(m.Before)} → {Scan.Bytes(m.After)}. Andre apper påvirker tallene.":"Filbuffer tømt. Ingen måledata.";
            }
        }catch(Win32Exception ex)when(ex.NativeErrorCode==1223){lastResult="Avbrutt.";}
        catch(Exception ex){lastResult="Kunne ikke frigjøre minne. "+ex.Message;}
        finally{optimizing=false;}
        if(panel!=null)memoryResult.Text=lastResult;
        else MessageBox.Show(lastResult,"Klar");
    }
}
