using System;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace KlarWin;
public partial class Main {
    void Apps(object sender,RoutedEventArgs e)=>ToolsWindow(false);
    void Security(object sender,RoutedEventArgs e)=>ToolsWindow(true);
    Window? programsWindow;
    Window? protectionWindow;
    void ToolsWindow(bool protection){
        if((protection ? protectionWindow : programsWindow) is Window existing){
            if(existing.WindowState==WindowState.Minimized)existing.WindowState=WindowState.Normal;
            existing.Activate();
            return;
        }
        string title=protection?"Beskyttelse":"Programoppdateringer";
        var stack=new StackPanel{Margin=new Thickness(22)};
        var window=new Window{Owner=this,Title=title,Width=680,Height=protection?610:495,ShowInTaskbar=false,
            WindowStartupLocation=WindowStartupLocation.CenterOwner,ResizeMode=ResizeMode.NoResize,
            Background=new LinearGradientBrush(protection?Color.FromRgb(123,14,79):Color.FromRgb(22,78,158),
                Color.FromRgb(21,9,56),55),Foreground=Brushes.White,Content=stack};
        var header=new StackPanel{Orientation=Orientation.Horizontal};
        header.Children.Add(Medal(protection?2:4,protection?"\uEA18":"\uE71D",42));
        header.Children.Add(new TextBlock{Text=title,FontSize=24,FontWeight=FontWeights.SemiBold,VerticalAlignment=VerticalAlignment.Center});
        stack.Children.Add(header);
        stack.Children.Add(new TextBlock{Margin=new Thickness(5,14,5,12),TextWrapping=TextWrapping.Wrap,
            Text=protection?"Defender viser systemets sanntidsvern. Klar sjekker filer etter lagring med ClamAV.":
            "WinGet kontakter pakkekilden når du søker. Ingen programmer installeres eller fjernes."});
        var output=new TextBox{IsReadOnly=true,IsReadOnlyCaretVisible=true,FontFamily=new FontFamily("Consolas"),
            VerticalScrollBarVisibility=ScrollBarVisibility.Auto,HorizontalScrollBarVisibility=ScrollBarVisibility.Auto,
            Padding=new Thickness(14),Background=new SolidColorBrush(Color.FromArgb(50,0,0,35)),
            BorderThickness=new Thickness(0),Foreground=Brushes.White,Height=protection?179:245,
            Text=protection?"Klikk på Les status.":"Velg Søk med WinGet for å se tilgjengelige oppdateringer."};
        stack.Children.Add(new Border{CornerRadius=new CornerRadius(14),Padding=new Thickness(4),
            Background=new SolidColorBrush(Color.FromArgb(28,255,255,255)),Child=output});
        var actions=new StackPanel{Orientation=Orientation.Horizontal,Margin=new Thickness(0,10,0,0)};
        stack.Children.Add(actions);
        Button Add(string name,Action run){
            var button=new Button{Content=name};
            button.Click+=(_,_)=>run();actions.Children.Add(button);return button;
        }
        var lifetime=new CancellationTokenSource();
        if(protection)protectionWindow=window;else programsWindow=window;
        var scanCaption=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromMilliseconds(400)};
        void Caption(){
            window.Title=job!=null ? title+"   ·   "+Heading.Text+" pågår" : title;
        }
        scanCaption.Tick+=(_,_)=>Caption();
        Caption();scanCaption.Start();
        window.Closed+=(_,_)=>{
            scanCaption.Stop();
            if(protection)protectionWindow=null;else programsWindow=null;
            lifetime.Cancel();lifetime.Dispose();
        };
        var query=Add(protection?"Les status":"Søk med WinGet",()=>{});
        query.Click+=async (_,_)=>{
            query.IsEnabled=actions.IsEnabled=false;
            output.Text=protection?"Leser status …":"Ser etter oppdateringer …";
            try{output.Text=await ReadTools(protection,lifetime.Token);}
            catch(OperationCanceledException){output.Text="Tidsavbrudd. Prøv igjen.";}
            catch(Exception ex){output.Text=ex.Message;}
            finally{query.IsEnabled=actions.IsEnabled=true;}
        };
        if(protection){
            var toggle=new CheckBox{Content="Kontroller risikofiler på lokale disker etter lagring mens Klar kjører (ClamAV)",
                Foreground=Brushes.White,IsChecked=File.Exists(GuardPath),Margin=new Thickness(4,10,0,4)};
            var all=new CheckBox{Content="Alle filtyper på overvåkede disker etter lagring (øker ressursbruk)",
                Foreground=Brushes.White,IsChecked=File.Exists(AllPath),IsEnabled=toggle.IsChecked==true,Margin=new Thickness(4)};
            var removable=new CheckBox{Content="Inkluder flyttbare disker",Foreground=Brushes.White,IsChecked=File.Exists(ExternalPath),IsEnabled=toggle.IsChecked==true,Margin=new Thickness(4)};
            removable.Click+=(_,_)=>SetGuard(true,all.IsChecked,removable.IsChecked);
            var status=new TextBlock{Text=guardStatus,TextWrapping=TextWrapping.Wrap};
            toggle.Click+=(_,_)=>{removable.IsEnabled=all.IsEnabled=toggle.IsChecked==true;SetGuard(all.IsEnabled,all.IsChecked);status.Text=guardStatus;};
            all.Click+=(_,_)=>SetGuard(true,all.IsChecked);
            stack.Children.Add(toggle);stack.Children.Add(all);stack.Children.Add(removable);stack.Children.Add(status);
            var refresh=new System.Windows.Threading.DispatcherTimer{Interval=TimeSpan.FromSeconds(1)};
            refresh.Tick+=(_,_)=>status.Text=Antivirus.LoadStatus+"\n"+guardStatus+"\n"+defenderStatus+"\n"+defenderEvent;
            refresh.Start();
            window.Closed+=(_,_)=>refresh.Stop();
            window.Loaded+=(_,_)=>query.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if(toggle.IsChecked!=true && Directory.Exists(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),"ClamAV","database")))
                _=Task.Run(()=>{if(Antivirus.Pressure()==0)Antivirus.Prepare();});
            var scan=Add("ClamAV • Nedlastinger",()=>{});
            scan.Click+=async (_,_)=>{
                scan.IsEnabled=query.IsEnabled=false;
                output.Text="Kontrollerer Nedlastinger … Lukk vinduet for å avbryte.";
                var clock=Stopwatch.StartNew();
                try{output.Text=await Antivirus.Run(Downloads(),lifetime.Token)+$"\n{clock.Elapsed.TotalSeconds:N2} s";}
                catch(OperationCanceledException){output.Text="Avbrutt";}
                catch(Exception ex){output.Text=ex.Message;}
                finally{scan.IsEnabled=query.IsEnabled=true;}
            };
            Add("Windows-sikkerhet ↗",()=>Open("windowsdefender:"));
        }
        else{
            Add("Installerte apper ↗",()=>Open("ms-settings:appsfeatures"));
            Add("Oppstart ↗",()=>Open("ms-settings:startupapps"));
        }
        window.Loaded+=(_,_)=>Fade(stack);
        window.Show();
    }
    static async Task<string> ReadTools(bool protection,CancellationToken lifetime,bool summary=false){
        var path=protection?Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"):
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),@"Microsoft\WindowsApps\winget.exe");
        var start=new ProcessStartInfo(path){CreateNoWindow=true,UseShellExecute=false,
            RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=Encoding.UTF8};
        if(protection){
            start.ArgumentList.Add("-NoProfile");start.ArgumentList.Add("-NonInteractive");start.ArgumentList.Add("-Command");
            start.ArgumentList.Add(summary ? """
                $ErrorActionPreference='Stop'
                $s=Get-MpComputerStatus
                function Bit($v){if($null -eq $v){'?'}elseif($v){'1'}else{'0'}}
                $normal=if($s.AMRunningMode){Bit ($s.AMRunningMode -eq 'Normal')}else{'?'}
                "$(Bit $s.AntivirusEnabled)$(Bit $s.RealTimeProtectionEnabled)$(Bit $s.OnAccessProtectionEnabled)$normal"
                """ : """
                $ErrorActionPreference='Stop'
                [Console]::OutputEncoding=[Text.Encoding]::UTF8
                $s=Get-MpComputerStatus
                function State($v){if($null -eq $v){'Ukjent'}elseif($v){'På'}else{'Av'}}
                "Defender-modus           $($s.AMRunningMode)"
                "Antivirus                $(State $s.AntivirusEnabled)"
                "Sanntidsbeskyttelse      $(State $s.RealTimeProtectionEnabled)"
                "Kontroll ved tilgang    $(State $s.OnAccessProtectionEnabled)"
                "Atferdsovervåking        $(State $s.BehaviorMonitorEnabled)"
                "Signaturversjon          $($s.AntivirusSignatureVersion)"
                "Sist oppdatert           $($s.AntivirusSignatureLastUpdated)"
                "Siste hurtigskanning     $($s.QuickScanEndTime)"
                "Siste fullskanning       $($s.FullScanEndTime)"
                """);
        }else{
            foreach(var arg in new[]{"upgrade","--source","winget","--disable-interactivity"})start.ArgumentList.Add(arg);
        }
        using var timeout=CancellationTokenSource.CreateLinkedTokenSource(lifetime);
        timeout.CancelAfter(TimeSpan.FromSeconds(60));
        using var process=Process.Start(start)??throw new IOException("Verktøyet kunne ikke åpnes.");
        var stdout=process.StandardOutput.ReadToEndAsync();
        var stderr=process.StandardError.ReadToEndAsync();
        try {await process.WaitForExitAsync(timeout.Token);}
        catch(OperationCanceledException){try{process.Kill();}catch(InvalidOperationException){} throw;}
        string result=(await stdout).Trim(),error=(await stderr).Trim();
        if(process.ExitCode!=0)return $"Kontrollen ble ikke fullført ({process.ExitCode}).\n{error}\n{result}";
        return result.Length==0?"Ingen data fra verktøyet.":result;
    }
}
