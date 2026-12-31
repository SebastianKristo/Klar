using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Linq;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace KlarWin;
public partial class Main {
    sealed record Sample(long Time,Dictionary<(int id,long start),(string name,ulong ticks,long bytes)> Apps);
    sealed record Consumer(string Name,long Ram,double Cpu);
    Sample? previousSample;
    List<Consumer> top=[];
    bool collecting,expanded;
    bool rankCpu;
    StackPanel previewRows=null!;
    IEnumerable<Consumer> Leaders(bool cpu){
        var scores=top.Select(p=>cpu?p.Cpu:(double)p.Ram).ToArray();
        return Native.Leaders(scores).Select(i=>top[i]);
    }
    void Preview(){
        previewRows.Children.Clear();
        foreach(var item in Leaders(rankCpu)){
            var row=new DockPanel{Margin=new Thickness(4,4,4,4)};
            var percent=new TextBlock{Text=item.Cpu<0?"–":$"{item.Cpu:0.#} %",Width=68,TextAlignment=TextAlignment.Right,
                Foreground=item.Cpu>=75?Brushes.LightSalmon:item.Cpu>=40?Brushes.Khaki:Brushes.Lavender};
            var size=new TextBlock{Text=Scan.Bytes(item.Ram),Width=90,TextAlignment=TextAlignment.Right};
            DockPanel.SetDock(percent,Dock.Right);DockPanel.SetDock(size,Dock.Right);
            row.Children.Add(percent);row.Children.Add(size);
            row.Children.Add(new TextBlock{Text=item.Name,TextTrimming=TextTrimming.CharacterEllipsis});
            previewRows.Children.Add(row);
        }
        if(previewRows.Children.Count==0)previewRows.Children.Add(new TextBlock{Text="Samler målinger …"});
    }
    Border MakePreview(){
        var body=new StackPanel();
        var header=new DockPanel();
        var cpu=new Button{Padding=new Thickness(6,3,6,3),Width=61};
        var ram=new Button{Padding=new Thickness(6,3,6,3),Width=78};
        void Sort(bool byCpu){
            rankCpu=byCpu;
            cpu.Content=byCpu?"CPU ↓":"CPU";ram.Content=byCpu?"Minne":"Minne ↓";
            cpu.Foreground=byCpu?Brushes.Aquamarine:Brushes.Lavender;
            ram.Foreground=byCpu?Brushes.Lavender:Brushes.Aquamarine;
            Preview();
        }
        cpu.Click+=(_,_)=>Sort(true);ram.Click+=(_,_)=>Sort(false);
        DockPanel.SetDock(cpu,Dock.Right);DockPanel.SetDock(ram,Dock.Right);
        header.Children.Add(cpu);header.Children.Add(ram);
        header.Children.Add(new TextBlock{Text="Topp 5 prosesser",FontWeight=FontWeights.SemiBold});
        body.Children.Add(header);
        previewRows=new StackPanel();body.Children.Add(previewRows);Sort(rankCpu);
        return new Border{Child=body,Padding=new Thickness(12,8,12,11),Margin=new Thickness(4),
            CornerRadius=new CornerRadius(15),Background=new LinearGradientBrush(Color.FromArgb(56,160,137,255),Color.FromArgb(24,255,255,255),58)};
    }
    int requestId;
    StackPanel details=null!,list=null!;
    TextBlock detailName=null!,uptime=null!,processor=null!,numbers=null!;
    Polyline primary=null!,secondary=null!;
    readonly List<double> kernelSeries=[];
    static Sample Collect(){
        var s=new Sample(Stopwatch.GetTimestamp(),new());
        foreach(var proc in Process.GetProcesses()){
            using(proc){
                try{
                    if(proc.Id<=4||proc.HasExited)continue;
                    s.Apps[(proc.Id,proc.StartTime.Ticks)]=(proc.ProcessName,(ulong)proc.TotalProcessorTime.Ticks,proc.WorkingSet64);
                }catch(Exception ex)when(ex is InvalidOperationException or System.ComponentModel.Win32Exception or NotSupportedException){}
            }
        }
        return s;
    }
    async void UpdateConsumers(){
        if(collecting||panel==null)return;
        int id=requestId;
        collecting=true;
        try{
            var sample=await Task.Run(Collect);
            if(id!=requestId||panel==null)return;
            var older=previousSample;
            previousSample=sample;
            top=new();
            foreach(var pair in sample.Apps){
                var v=pair.Value;double busy=-1;
                if(older!=null&&older.Apps.TryGetValue(pair.Key,out var p)){
                    double dt=(sample.Time-older.Time)/(double)Stopwatch.Frequency;
                    busy=Native.klar_process_cpu(p.ticks,v.ticks,dt,TimeSpan.TicksPerSecond,(uint)Environment.ProcessorCount);
                }
                top.Add(new Consumer(v.name,v.bytes,busy));
            }
            Preview();
            if(expanded&&!networkMode&&extraMode<0)ShowConsumers();
        }catch(Exception ex)when(ex is System.ComponentModel.Win32Exception or InvalidOperationException){
            if(id==requestId)numbers.Text="Ingen tilgjengelige prosessdata";
        }finally{if(id==requestId)collecting=false;}
    }
    TextBlock rangeStats=null!,memoryResult=null!;
    StackPanel memoryTools=null!;
    bool optimizing;
    async void ReleaseMemory(object sender,RoutedEventArgs e){
        if(optimizing)return;
        optimizing=true;
        var button=(Button)sender;
        button.IsEnabled=false;
        memoryResult.Text="Frigjør minne i Klar …";
        try{
            var amount=await Task.Run(()=>{
                long before=GC.GetTotalMemory(false);
                GC.Collect(GC.MaxGeneration,GCCollectionMode.Optimized,true,true);
                return Math.Max(0,before-GC.GetTotalMemory(false));
            });
            memoryResult.Text=amount>0?"Minnet i Klar gikk ned med "+Scan.Bytes(amount):"Ingen målt nedgang i Klar.";
        }finally{button.IsEnabled=true;optimizing=false;}
    }
    void ShowConsumers(){
        rangeStats.Visibility=networkMode?Visibility.Collapsed:Visibility.Visible;
        memoryTools.Visibility=!networkMode&&memoryChart?Visibility.Visible:Visibility.Collapsed;
        if(networkMode){ShowTraffic();return;}
        section.Text="Prosesser       ·       Minne  /  CPU";
        monitorButton.Content="Åpne Oppgavebehandling  ↗";
        var history=memoryChart?memorySeries:cpuSeries;
        var summary=Native.Summary(history);
        rangeStats.Text=summary.Valid==0?"Samler målinger …":$"Siste {summary.Valid}   ·   Snitt {summary.Mean:0.#} %     Topp {summary.Peak:0.#} %";
        primary.Stroke=memoryChart?Brushes.Aquamarine:Brushes.MediumSlateBlue;
        primary.Points=new PointCollection(history.Select((v,i)=>new Point(9*(40-history.Count+i),122-1.18*v)));
        secondary.Visibility=memoryChart?Visibility.Hidden:Visibility.Visible;
        secondary.Points=new PointCollection(kernelSeries.Select((v,i)=>new Point(9*(40-kernelSeries.Count+i),122-1.18*v)));
        UpdatePlot();
        detailName.Text=memoryChart?"Minne":"CPU";
        numbers.Text=memoryChart?metrics[1].Text:cpuSeries.Count==0?"Måler …":$"Ledig {100-cpuSeries.Last():0.#} %     Bruker {cpuSeries.Last()-kernelSeries.Last():0.#} %     System {kernelSeries.Last():0.#} %";
        var elapsed=TimeSpan.FromMilliseconds(Environment.TickCount64);
        uptime.Text=$"Oppetid\n{elapsed.Days} d  {elapsed.Hours} t";
        processor.Text=memoryChart?StatsMemory():$"Logiske prosessorer\n{Environment.ProcessorCount}";
        list.Children.Clear();
        foreach(var app in Leaders(!memoryChart)){
            var row=new DockPanel{Margin=new Thickness(4,6,4,6)};
            var percentage=app.Cpu<0?"—":$"{app.Cpu:0.0} %";
            var value=new TextBlock{Text=$"{Scan.Bytes(app.Ram)}     {percentage}",Foreground=app.Cpu>=80?Brushes.LightSalmon:app.Cpu>=50?Brushes.Khaki:Brushes.White,FontWeight=FontWeights.SemiBold};
            DockPanel.SetDock(value,Dock.Right);row.Children.Add(value);
            row.Children.Add(new TextBlock{Text=app.Name,TextTrimming=TextTrimming.CharacterEllipsis,Margin=new Thickness(0,0,12,0)});
            list.Children.Add(row);
        }
        if(list.Children.Count==0)list.Children.Add(new TextBlock{Text="Samler prosessmålinger …",Opacity=.75});
    }
    static string StatsMemory(){
        var mem=new Memory{Length=(uint)System.Runtime.InteropServices.Marshal.SizeOf<Memory>()};
        return GlobalMemoryStatusEx(ref mem)?"Tilgjengelig\n"+Scan.Bytes((long)mem.Free):"Ingen minnedata";
    }
    void SetupDetails(Action close,Action monitor){
        details=new StackPanel{Margin=new Thickness(18)};
        var heading=new DockPanel();
        var x=new Button{Content="×",Padding=new Thickness(8,3,8,3),ToolTip="Lukk detaljer"};
        x.Click+=(_,_)=>close();DockPanel.SetDock(x,Dock.Right);heading.Children.Add(x);
        detailName=new TextBlock{FontWeight=FontWeights.SemiBold,FontSize=18};
        heading.Children.Add(detailName);details.Children.Add(heading);
        var graph=new Canvas{Width=351,Height=126,Margin=new Thickness(0,10,0,8)};
        for(int i=0;i<40;i++)graph.Children.Add(new Line{X1=9*i,X2=9*i,Y1=0,Y2=126,Stroke=Brushes.White,Opacity=.065});
        for(int j=0;j<15;j++)graph.Children.Add(new Line{X1=0,X2=351,Y1=9*j,Y2=9*j,Stroke=Brushes.White,Opacity=.065});
        primary=new Polyline{StrokeThickness=1.6};secondary=new Polyline{StrokeThickness=1.5,Stroke=Brushes.LightPink};
        SetupPlot(graph);
        graph.Children.Add(primary);graph.Children.Add(secondary);details.Children.Add(new Viewbox{Child=graph,StretchDirection=System.Windows.Controls.StretchDirection.DownOnly});
        numbers=new TextBlock{FontSize=12,Opacity=.85};details.Children.Add(numbers);
        rangeStats=LabelLine("",12);rangeStats.Foreground=Brushes.Lavender;details.Children.Add(rangeStats);
        var stats=new System.Windows.Controls.Primitives.UniformGrid{Columns=2,Margin=new Thickness(-4,13,-4,15)};
        uptime=new TextBlock();processor=new TextBlock();
        foreach(var t in new[]{uptime,processor}){
            t.LineHeight=21;t.FontWeight=FontWeights.SemiBold;
            stats.Children.Add(new Border{Child=t,Padding=new Thickness(12),Margin=new Thickness(4),CornerRadius=new CornerRadius(12),Background=new SolidColorBrush(Color.FromArgb(30,255,255,255))});
        }
        details.Children.Add(stats);
        memoryTools=new StackPanel{Margin=new Thickness(0,0,0,12)};
        var actions=new System.Windows.Controls.Primitives.UniformGrid{Columns=2};
        memoryTools.Children.Add(actions);
        var system=new Button{Content="Frigjør minne …",IsEnabled=!optimizing};
        system.Click+=SystemMemory;actions.Children.Add(system);
        var release=new Button{Content="Bare Klar",IsEnabled=!optimizing};
        release.Click+=ReleaseMemory;actions.Children.Add(release);
        memoryResult=LabelLine(lastResult,12);
        memoryResult.HorizontalAlignment=HorizontalAlignment.Center;
        memoryTools.Children.Add(memoryResult);details.Children.Add(memoryTools);
        details.Children.Add(section=new TextBlock{Text="Størst forbruk",FontWeight=FontWeights.SemiBold,FontSize=16});
        list=new StackPanel{Height=158,Margin=new Thickness(0,8,0,4)};details.Children.Add(list);
        monitorButton=new Button{Content="Åpne Oppgavebehandling  ↗"};
        monitorButton.Click+=(_,_)=>monitor();details.Children.Add(monitorButton);
    }
    void AnimateDetails(){
        if(!SystemParameters.ClientAreaAnimation)return;
        RevealPlot();Fade(details);
        var slide=new TranslateTransform();details.RenderTransform=slide;
        slide.BeginAnimation(TranslateTransform.XProperty,new DoubleAnimation(22,0,TimeSpan.FromMilliseconds(320)){EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}});
    }
}
