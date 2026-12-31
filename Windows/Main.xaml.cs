using System;
using System.IO;
using System.Linq;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using Forms=System.Windows.Forms;
using Microsoft.VisualBasic.FileIO;
using Button=System.Windows.Controls.Button;

namespace KlarWin;
public partial class Main:Window {
    readonly Forms.NotifyIcon tray=new();
    readonly DispatcherTimer timer=new(){Interval=TimeSpan.FromSeconds(3)};
    CancellationTokenSource? job;
    Report? report;
    readonly System.Collections.Generic.Dictionary<string,Finding> copies=new(StringComparer.OrdinalIgnoreCase);
    Window? panel;
    bool moving;
    bool stopMoving;
    string activity="";
    string[] roots=[];
    string rootTitle=>roots.Length>1?$"{roots.Length} valgte mapper":scanRoot;
    void UpdateActivity(string value){
        Status.Text=activity=value;
        if(panel!=null)RefreshActivity();
    }
    void StopActivity(){
        if(job!=null)job.Cancel();
        if(moving)stopMoving=true;
        UpdateActivity("Stopper …");
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Memory {
        public uint Length,Load;
        public ulong Total,Free,Page,PageFree,Virtual,VirtualFree,Extended;
    }
    [DllImport("kernel32.dll")] static extern bool GlobalMemoryStatusEx(ref Memory memory);
    static string Drive(){
        try{
            var disk=new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)!);
            return $"{disk.Name}   {Scan.Bytes(disk.AvailableFreeSpace)} ledig";
        }catch{return "Disk utilgjengelig";}
    }
    public Main(){
        InitializeComponent();NavigationArt();
        tray.Icon=System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!)??System.Drawing.SystemIcons.Application;
        tray.Text="Klar";tray.Visible=true;
        tray.MouseClick+=(_,_)=>Dispatcher.Invoke(()=>ShowTray(this,new RoutedEventArgs()));
        timer.Tick+=(_,_)=>{Disk.Text=Drive();if(panel!=null)ReadPanel();};
        Disk.Text=Drive();
        IsVisibleChanged+=(_,_)=>RefreshTimer();
        Closing+=(_,e)=>{if(moving){e.Cancel=true;return;}defenderLifetime.Cancel();guardJob?.Cancel();job?.Cancel();panel?.Close();timer.Stop();tray.Visible=false;tray.Dispose();};
        StateChanged+=(_,_)=>{if(WindowState==WindowState.Minimized)Hide();};
        Loaded+=(_,_)=>{_=ObserveDefender(defenderLifetime.Token);if(File.Exists(GuardPath))SetGuard(true);_ = WatchReleases();Fade(Intro);Polish();if(!File.Exists(welcomePath))Welcome(this,new RoutedEventArgs());};
    }
    void RefreshTimer(){if(IsVisible||panel!=null)timer.Start();else timer.Stop();}
    static void Fade(UIElement el){
        if(SystemParameters.ClientAreaAnimation)el.BeginAnimation(OpacityProperty,new DoubleAnimation(0,1,TimeSpan.FromMilliseconds(280)));
    }
    void Open(string path,string args=""){
        try{Process.Start(new ProcessStartInfo(path,args){UseShellExecute=true});}
        catch(Exception ex){Status.Text=ex.Message;}
    }
    void Performance(object s,RoutedEventArgs e)=>Open(Path.Combine(Environment.SystemDirectory,"Taskmgr.exe"));
    void Storage(object s,RoutedEventArgs e)=>Open("ms-settings:storagesense");
    void Home(object s,RoutedEventArgs e){
        if(job!=null||moving)return;
        LensPanel.Visibility=Visibility.Collapsed;report=null;copies.Clear();Files.ItemsSource=null;
        Heading.Text="Klar";Headline.Text="Smart pleie";Features.Visibility=Visibility.Visible;
        Subtitle.Text="Finn store filer, installasjonsfiler og duplikater i Nedlastinger.";
        Results.Visibility=Visibility.Collapsed;Intro.Visibility=Visibility.Visible;
        Go.Content="Skann";Status.Text="";Fade(Intro);
    }
    void Choose(object s,RoutedEventArgs e){
        if(job!=null||moving)return;
        var picker=new Microsoft.Win32.OpenFolderDialog{Title="Velg én eller flere mapper",Multiselect=true};
        if(picker.ShowDialog(this)==true)_=Run(picker.FolderNames[0],false,false,picker.FolderNames);
    }
    void Cleanup(object s,RoutedEventArgs e){
        if(job==null&&!moving)_=Run(Path.GetTempPath(),true);
    }
    [DllImport("shell32.dll")]
    static extern int SHGetKnownFolderPath(in Guid id,uint flags,IntPtr token,out IntPtr path);
    static string Downloads(){
        var id=new Guid("374DE290-123F-4565-9164-39C4925E467B");
        int hr=SHGetKnownFolderPath(in id,0,IntPtr.Zero,out var ptr);
        try{
            if(hr==0 && Marshal.PtrToStringUni(ptr) is string folder)return folder;
            return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),"Downloads");
        }finally{Marshal.FreeCoTaskMem(ptr);}
    }
    void Start(object s,RoutedEventArgs e){
        if(job!=null){StopActivity();return;}
        if(!moving)_=Run(Downloads(),false);
    }
    async Task Run(string path,bool temp,bool lens=false,string[]? selection=null){
        roots=Scan.Roots(selection??[path]);
        scanRoot=roots.Length>1?"":roots[0];
        Home(this,new RoutedEventArgs());
        using var token=new CancellationTokenSource();
        MoreRoots.Visibility=temp?Visibility.Collapsed:Visibility.Visible;
        job=token;Features.Visibility=Visibility.Collapsed;Play("start");Polish();
        Heading.Text=temp?"Opprydding":lens?"Plasslinse":selection==null?"Smart pleie":"Mine filer";
        Headline.Text="Skanner PC-en …";Subtitle.Text=temp?"Ser etter midlertidige filer eldre enn sju dager.":"Sammenligner filer og ser etter duplikater.";
        if(lens)Subtitle.Text="Måler mapper og filer …";
        UpdateActivity("Leser mapper …");Go.Content="Stopp";
        ScanBar.Visibility=Visibility.Visible;ScanBar.IsIndeterminate=true;
        var pulse=new DoubleAnimation(1,.54,TimeSpan.FromMilliseconds(870)){AutoReverse=true,RepeatBehavior=RepeatBehavior.Forever};
        if(SystemParameters.ClientAreaAnimation)Logo.BeginAnimation(OpacityProperty,pulse);
        try{
            var progress=new Progress<int>(n=>{if(job==token&&!token.IsCancellationRequested)UpdateActivity($"{n:N0} filer undersøkt");});
            IProgress<(int done,int total)> compare=new Progress<(int done,int total)>(n=>{
                if(job!=token||token.IsCancellationRequested||n.total==0)return;
                ScanBar.IsIndeterminate=false;ScanBar.Maximum=n.total;ScanBar.Value=n.done;
                UpdateActivity($"Sammenligner filer  ·  {n.done:N0} av {n.total:N0}");
            });
            bool photos=PhotoSearch.IsChecked==true;
            IProgress<(int done,int total)> visual=new Progress<(int done,int total)>(n=>{
                if(job!=token||token.IsCancellationRequested||n.total==0)return;
                ScanBar.IsIndeterminate=false;ScanBar.Maximum=n.total;ScanBar.Value=n.done;
                UpdateActivity($"Sammenligner bilder  ·  {n.done:N0} av {n.total:N0}");
            });
            var scanTimer=System.Diagnostics.Stopwatch.StartNew();
            report=await Task.Run(()=>Scan.Run(path,temp,token.Token,((IProgress<int>)progress).Report,lens,roots,(done,total)=>compare.Report((done,total)),photos?Photos.Thumbnail:null,(done,total)=>visual.Report((done,total))));
            token.Token.ThrowIfCancellationRequested();
            scanTimer.Stop();
            foreach(var item in report.Items)if(item.Reference!=null)copies[item.Path]=item;
            Query.Clear();
            Filter.ItemsSource=new[]{"Alle kategorier"}.Concat(report.Items.Select(x=>x.Group).Distinct().Order()).ToList();
            Filter.SelectedIndex=0;Refresh();
            Status.Text=$"{report.Count:N0} filer undersøkt   ·   {report.Skipped:N0} hoppet over   ·   {scanTimer.Elapsed.TotalSeconds:N2} s";
            Intro.Visibility=Visibility.Collapsed;Results.Visibility=Visibility.Visible;Fade(Results);Play("finish");
        }catch(Exception ex){
            Play("stop");job=null;Home(this,new RoutedEventArgs());
            Status.Text=ex is OperationCanceledException?"Skanning stoppet.":ex.Message;
        }finally{ScanBar.IsIndeterminate=false;ScanBar.Visibility=Visibility.Collapsed;Logo.BeginAnimation(OpacityProperty,null);job=null;if(panel!=null)RefreshActivity();}
    }
    void FileSelection(object sender,SelectionChangedEventArgs e){
        if(CompareButton!=null)CompareButton.Visibility=Files.SelectedItems.Count==1 && Files.SelectedItem is Finding f && f.Reference!=null ? Visibility.Visible:Visibility.Collapsed;
    }
    void FilterChanged(object s,SelectionChangedEventArgs e)=>Refresh();
    void Search(object s,TextChangedEventArgs e)=>Refresh();
    void Refresh(){
        if(report==null)return;
        var list=report.Items.Where(x=>(Filter.SelectedIndex<=0||x.Group==(string)Filter.SelectedItem)&&x.Path.Contains(Query.Text,StringComparison.OrdinalIgnoreCase)).DistinctBy(x=>x.Path,StringComparer.OrdinalIgnoreCase).Select(x=>Filter.SelectedIndex<=0&&copies.TryGetValue(x.Path,out var copy)?copy:x).ToList();
        Files.ItemsSource=list;Count.Text=$"{list.Count:N0} treff";
    }
    void StopMoveClick(object sender,RoutedEventArgs e)=>StopActivity();
    void Reveal(object s,RoutedEventArgs e){
        if(Files.SelectedItem is Finding f)Open(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),"/select,\""+f.Path+"\"");
    }
    async void Recycle(object s,RoutedEventArgs e){
        var items=Files.SelectedItems.Cast<Finding>().ToArray();
        if(items.Length==0||report==null||moving)return;
        if(items.Length>20){Status.Text="Velg inntil 20 filer om gangen.";return;}
        try{
            if(items.Any(x=>x.Path.StartsWith(@"\\")||new DriveInfo(Path.GetPathRoot(x.Path)!).DriveType!=DriveType.Fixed)){
                Status.Text="Velg filer på en lokal, fast disk. Andre volumer kan vises i Utforsker.";return;
            }
        }catch(Exception ex){Status.Text=ex.Message;return;}
        var originals=report.Items.Where(x=>x.Reference!=null).Select(x=>x.Reference!).ToHashSet(StringComparer.OrdinalIgnoreCase);
        if(items.Any(x=>originals.Contains(x.Path))){Status.Text="Behold referansefilene. Velg andre filer i listen.";return;}
        string warning=items.Any(x=>copies.TryGetValue(x.Path,out var pair)&&pair.Similar!=null)?"Lignende bilder kan være forskjellige. Sjekk begge bildene før du fortsetter.\n\n":"";
        bool preview=ReferenceEquals(s,DryRun);
        if(!preview && MessageBox.Show(this,warning+"Flytte valgte filer til papirkurven? Avbryt hvis Windows varsler om permanent sletting. Synkroniserte filer kan påvirke andre enheter.\n\n"+string.Join("\n",items.Select(x=>x.Path)),"Klar",MessageBoxButton.YesNo,MessageBoxImage.Warning,MessageBoxResult.No)!=MessageBoxResult.Yes)return;
        MoreRoots.IsEnabled=false;moving=true;stopMoving=false;DryRun.IsEnabled=Remove.IsEnabled=false;StopMove.Visibility=Visibility.Visible;int done=0,attempted=0;
        try{
            foreach(var f in items){
                if(stopMoving)break;
                UpdateActivity($"Behandler {++attempted} av {items.Length} …");
                var check=report.Items.FirstOrDefault(x=>x.Path==f.Path&&x.Original!=null)??f;
                if(!await Task.Run(()=>Scan.Verified(check,CancellationToken.None))||!f.Unchanged())continue;
                if(stopMoving)break;
                if(preview){done++;continue;}
                FileSystem.DeleteFile(f.Path,UIOption.AllDialogs,RecycleOption.SendToRecycleBin,UICancelOption.ThrowException);
                report.Items.RemoveAll(x=>x.Path==f.Path);copies.Remove(f.Path);done++;
            }
            Status.Text=(stopMoving?"Stoppet. ":"")+(preview ? $"{done} av {items.Length} bestod kontrollen. Ingen filer flyttet." : $"{done} av {items.Length} flyttet. Se papirkurven for gjenoppretting.");
        }catch(Exception ex){Status.Text="Stoppet. "+ex.Message;}
        finally{moving=false;MoreRoots.IsEnabled=true;DryRun.IsEnabled=Remove.IsEnabled=true;StopMove.Visibility=Visibility.Collapsed;Refresh();if(panel!=null)RefreshActivity();}
    }
}
