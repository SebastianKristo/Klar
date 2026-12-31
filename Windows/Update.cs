using System;
using System.IO;
using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace KlarWin;
public partial class Main {
    string? availableRelease;
    const string GitHub="https://github.com/SebastianKristo/Klar/releases/latest/download";
    async System.Threading.Tasks.Task WatchReleases(){
        while(IsLoaded){
            try {
                var r=await KlarRelease.Check(GitHub);
                var installed=typeof(Main).Assembly.GetName().Version!.ToString(3);
                availableRelease=Native.VersionKey(r.version)>Native.VersionKey(installed) ? r.version : null;
                ReleaseButton.Content=availableRelease!=null
                    ? "Oppdater til "+r.version : "Oppdater Klar …";
            } catch(Exception ex){ Debug.WriteLine(ex.Message); }
            await System.Threading.Tasks.Task.Delay(TimeSpan.FromHours(6));
        }
    }
    void CheckKlar(object sender,RoutedEventArgs e){
        var current=typeof(Main).Assembly.GetName().Version!.ToString(3);
        var body=new StackPanel{Margin=new Thickness(24)};
        var dialog=new Window{Owner=this,Title="Oppdater Klar",Width=495,SizeToContent=SizeToContent.Height,
            WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize,
            Background=new SolidColorBrush(Color.FromRgb(34,19,81)),Foreground=Brushes.White,Content=body};
        var source=new TextBox{Padding=new Thickness(7),Margin=new Thickness(0,12,0,8)};
        var note=new TextBlock{TextWrapping=TextWrapping.Wrap,Text="Velg mappen med Klar-Windows-x64.json og ZIP-filen eller oppgi en HTTPS-adresse.",Margin=new Thickness(4,10,4,10)};
        var browse=new Button{Content="Velg mappe …"};
        var check=new Button{Content="Se etter oppdateringer"};
        var buttons=new StackPanel{Orientation=Orientation.Horizontal,HorizontalAlignment=HorizontalAlignment.Right};
        buttons.Children.Add(browse);
        buttons.Children.Add(check);
        body.Children.Add(new TextBlock{Text="Klar "+current,FontSize=23,FontWeight=FontWeights.SemiBold});
        body.Children.Add(source);
        body.Children.Add(note);
        body.Children.Add(buttons);
        source.Text=GitHub;
        source.ToolTip="GitHub sjekkes ved oppstart og hver sjette time. Du kan også velge en lokal mappe.";
        browse.Click+=(_,_)=>{
            var picker=new Microsoft.Win32.OpenFolderDialog();
            if(picker.ShowDialog(dialog)==true)source.Text=picker.FolderName;
        };
        dialog.Closing+=(_,args)=>args.Cancel=!body.IsEnabled;
        check.Click+=async (_,_)=>{
            string? stage=null;
            try {
                body.IsEnabled=false;
                note.Text="Ser etter oppdateringer …";
                var path=source.Text.Trim();
                var release=await KlarRelease.Check(path);

                if(Native.VersionKey(release.version)<=Native.VersionKey(current)){
                    note.Text="Du har nyeste versjon fra denne kilden.";return;
                }
                note.Text="Klar "+release.version+" er tilgjengelig.";
                if(MessageBox.Show(dialog,"Installer Klar "+release.version+" og start appen på nytt?","Oppdater Klar",
                    MessageBoxButton.YesNo,MessageBoxImage.Question)!=MessageBoxResult.Yes)return;
                if(job!=null||moving)throw new IOException("Fullfør aktive oppgaver først.");
                note.Text="Henter og kontrollerer pakken …";
                var root=AppContext.BaseDirectory;
                stage=Path.Combine(root,".klar-"+Guid.NewGuid().ToString("N"));
                await System.Threading.Tasks.Task.Run(()=>release.Stage(path,stage));
                if(job!=null||moving)throw new IOException("Fullfør aktive oppgaver først.");
                var ps=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe")){
                    WorkingDirectory=root,UseShellExecute=false,CreateNoWindow=true};
                ps.ArgumentList.Add("-NoProfile");
                ps.ArgumentList.Add("-NonInteractive");
                ps.ArgumentList.Add("-Command");
                ps.ArgumentList.Add(InstallScript);
                ps.Environment["KLAR_STAGE"]=stage;
                ps.Environment["KLAR_PID"]=Environment.ProcessId.ToString();
                if(Process.Start(ps)==null)throw new IOException("Kunne ikke starte oppdateringen.");
                stage=null;
                body.IsEnabled=true;
                dialog.Close();
                Application.Current.Shutdown();
            } catch(Exception ex){
                note.Text="Oppdateringen stoppet. "+ex.Message;
                if(stage!=null && Directory.Exists(stage))try{Directory.Delete(stage,true);}catch(IOException){}
            } finally {body.IsEnabled=true;}
        };
        dialog.ContentRendered+=(_,_)=>check.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        dialog.ShowDialog();
    }
    const string InstallScript="""
        $ErrorActionPreference='Stop'
        $stage=$env:KLAR_STAGE
        $old=Join-Path $stage 'previous'
        $root=[IO.Path]::GetDirectoryName($stage)
        $exe=Join-Path $root 'Klar.exe'
        try {
            $app=Get-Process -Id $env:KLAR_PID -ErrorAction SilentlyContinue
            if ($app -and !$app.WaitForExit(30000)) {throw 'Klar kjører fortsatt.'}
            [IO.Directory]::CreateDirectory($old) | Out-Null
            $files=@('klar_core.dll','Klar.exe')
            foreach ($f in $files) {
                [IO.File]::Replace((Join-Path $stage $f),(Join-Path $root $f),(Join-Path $old $f))
            }
            Start-Process -FilePath $exe -WorkingDirectory $root
        } catch {
            $reason=$_.Exception.Message
            foreach ($f in $files) {
                $backup=Join-Path $old $f
                if ([IO.File]::Exists($backup)) {
                    try {[IO.File]::Copy($backup,(Join-Path $root $f),$true)}
                    catch {$reason+="`nGjenopprett manuelt fra $old"}
                }
            }
            Add-Type -AssemblyName PresentationFramework
            [System.Windows.MessageBox]::Show($reason,'Oppdatering av Klar stoppet')
        }
        """;
}
