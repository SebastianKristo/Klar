using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Media.Animation;
using Forms=System.Windows.Forms;
using Path=System.IO.Path;

namespace KlarWin;
public partial class Main {
    [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out ulong idle,out ulong kernel,out ulong user);
    readonly List<double> cpuSeries=new(),memorySeries=new();
    ulong[]? lastCpu;
    long lastTime;
    Dictionary<string,(ulong rx,ulong tx)> totals=new();
    readonly Image[] indicators=new Image[4];
    readonly TextBlock[] metrics=new TextBlock[6];
    TextBlock health=null!,tip=null!,engineLabel=null!,defenderLabel=null!;
    Polyline chart=null!;
    bool memoryChart;
    TextBlock scoreLabel=null!;
    readonly Polyline[] traces=new Polyline[6];
    readonly List<double> diskHistory=new(),batteryHistory=new();
    static PointCollection Curve(IEnumerable<double> history,double width,double height,double max=100){
        var y=Native.Plot(history,max);
        return new PointCollection(y.Select((v,i)=>new Point(width*i/Math.Max(1,y.Length-1),height*(1-v))));
    }
    void DrawCards(int battery){
        if(storage.Total>0)diskHistory.Add(storage.Fraction*100);
        if(battery>=0)batteryHistory.Add(battery);
        if(diskHistory.Count>40)diskHistory.RemoveAt(0);
        if(batteryHistory.Count>40)batteryHistory.RemoveAt(0);
        traces[0].Points=Curve(diskHistory,135,20);
        traces[1].Points=Curve(memorySeries,135,20);
        traces[2].Points=Curve(batteryHistory,135,20);
        traces[3].Points=Curve(cpuSeries,135,20);
        var rx=traffic.Select(t=>(double)t.Item1).ToArray();
        traces[4].Points=Curve(rx,135,20,Math.Max(1,rx.DefaultIfEmpty().Max()));
        int score=cpuSeries.Count>0 && memorySeries.Count>0 && storage.Total>0 ?
            Native.klar_health(cpuSeries.Last(),memorySeries.Last(),storage.Fraction*100,0):-1;
        scoreLabel.Text=score<0?"–":score.ToString();
        scoreLabel.Foreground=score<0?Brushes.Lavender:score<60?Brushes.LightSalmon:Brushes.Aquamarine;
    }
    int advice;
    TextBlock activityTitle=null!;
    Button stopTask=null!;
    void RefreshActivity(){
        bool busy=job!=null||moving;
        activityTitle.Text=moving?"Opprydding":job!=null?"Skanning pågår":report!=null?"Skanningen er ferdig":"Dagens anbefaling";
        stopTask.Visibility=busy?Visibility.Visible:Visibility.Collapsed;
        stopTask.IsEnabled=!stopMoving || !moving;
        tip.Text=busy?activity+"   ·   Vis":report!=null?$"{report.Count:N0} filer undersøkt   ·   Vis resultater":new[]{"Skann Nedlastinger","Finn store mapper i Plasslinse","Vis apper med høy minnebruk","Se CPU-bruk i Oppgavebehandling","Åpne strøminnstillinger"}[advice];
    }
    void ReadPanel(){
        if(panel==null)return;
        long free=0,total=0;
        try{
            var d=new DriveInfo(Path.GetPathRoot(Environment.SystemDirectory)!);
            free=d.AvailableFreeSpace;total=d.TotalSize;
            metrics[0].Text=Scan.Bytes(free)+" ledig";
        }catch{metrics[0].Text="Utilgjengelig";}
        Native.klar_capacity(ref storage,free,total);
        var mem=new Memory{Length=(uint)Marshal.SizeOf<Memory>()};
        if(GlobalMemoryStatusEx(ref mem)){
            memorySeries.Add(mem.Load);
            metrics[1].Text=$"{mem.Load} % i bruk";
        }
        if(GetSystemTimes(out var idle,out var kernel,out var user)&&kernel>=idle){
            ulong[] ticks=[user,kernel-idle,idle];
            var parts=new double[2];
            if(lastCpu!=null && Native.klar_cpu(lastCpu,ticks,parts)){
                kernelSeries.Add(parts[1]);cpuSeries.Add(parts.Sum());metrics[3].Text=$"Belastning {cpuSeries.Last():0.#} %";
            }
            lastCpu=ticks;
        }
        foreach(var list in new[]{cpuSeries,memorySeries,kernelSeries})if(list.Count>40)list.RemoveRange(0,list.Count-40);
        var history=memoryChart?memorySeries:cpuSeries;
        chart.Stroke=memoryChart?Brushes.Aquamarine:Brushes.Plum;
        chart.Points=Curve(history,312,52);
        var power=Forms.SystemInformation.PowerStatus;
        var level=power.BatteryLifePercent;
        bool onBattery=power.PowerLineStatus==Forms.PowerLineStatus.Offline;
        int percent=power.BatteryChargeStatus.HasFlag(Forms.BatteryChargeStatus.NoSystemBattery)||level<0||level>1?-1:(int)Math.Round(level*100);
        charge=percent;
        source=power.PowerLineStatus switch {
            Forms.PowerLineStatus.Offline=>"På batteri",
            Forms.PowerLineStatus.Online=>power.BatteryChargeStatus!=Forms.BatteryChargeStatus.Unknown && power.BatteryChargeStatus.HasFlag(Forms.BatteryChargeStatus.Charging)?"Lader":"Tilkoblet strøm",
            _=>"Ukjent strømkilde"
        };
        remaining=onBattery?power.BatteryLifeRemaining:-1;
        metrics[2].Text=charge<0?"Ingen batteridata":charge+" % · "+source;
        try{
            var next=new Dictionary<string,(ulong,ulong)>();
            long now=Stopwatch.GetTimestamp();
            var incoming=received;var outgoing=sent;
            adapters.Clear();bool sampled=false;
            double elapsed=(now-lastTime)/(double)Stopwatch.Frequency;
            foreach(var n in NetworkInterface.GetAllNetworkInterfaces().Where(n=>n.OperationalStatus==OperationalStatus.Up && n.NetworkInterfaceType is NetworkInterfaceType.Ethernet or NetworkInterfaceType.Wireless80211)){
                var s=n.GetIPStatistics();var rx=(ulong)s.BytesReceived;var tx=(ulong)s.BytesSent;
                if(totals.TryGetValue(n.Id,out var old)){
                    Native.klar_delta(ref incoming,old.rx,rx);Native.klar_delta(ref outgoing,old.tx,tx);sampled=true;
                }
                adapters.Add($"{n.Name}     ↓ {Scan.Bytes((long)rx)}   ↑ {Scan.Bytes((long)tx)}");
                next[n.Id]=(rx,tx);
            }
            Native.klar_tick(ref incoming,elapsed);Native.klar_tick(ref outgoing,elapsed);
            received=incoming;sent=outgoing;
            long down=received.Rate,up=sent.Rate;
            if(sampled)traffic.Add((down,up));else traffic.Clear();
            if(traffic.Count>40)traffic.RemoveAt(0);
            metrics[4].Text=next.Count==0?"Frakoblet":!sampled?"Måler …":$"↓ {Scan.Bytes(down)}/s\n↑ {Scan.Bytes(up)}/s";
            totals=next;lastTime=now;
        }catch(NetworkInformationException){adapters.Clear();traffic.Clear();totals.Clear();metrics[4].Text="Utilgjengelig";}
        if(extraMode==5)RefreshVolumes();
        else {
            try{metrics[5].Text=DriveInfo.GetDrives().Count(d=>d.DriveType==DriveType.Removable)+" flyttbare disker";}
            catch(IOException){metrics[5].Text="Utilgjengelig";}
        }
        double[] levels=[storage.Fraction*100,mem.Load,percent,cpuSeries.LastOrDefault()];
        int[] hues=[6,4,1,8];
        for(int i=0;i<4;i++){
            uint warning=Native.klar_gauge(levels[i],(uint)i);
            indicators[i].Source=Face(warning==2?2:warning==1?3:hues[i]);
        }
        var recent=Native.Summary(cpuSeries);
        advice=Native.klar_advice(free,total,mem.Load/100.0,recent.Recent,recent.Consecutive,onBattery?percent:-1,0);
        engineLabel.Text=Antivirus.LoadStatus;
        defenderLabel.Text="◇   "+defenderStatus;
        health.Text="PC-status   "+new[]{"Normal","Lite plass","Høy minnebruk","Høy CPU-bruk","Lite batteri"}[advice];
        health.Foreground=advice==0?Brushes.Aquamarine:Brushes.Khaki;
        DrawCards(percent);
        RefreshActivity();
        if(extraMode==2)RefreshSensors();
        if(extraMode>=0)UpdateExtra();else if(expanded)ShowConsumers();
        UpdateConsumers();
    }
    void OpenMonitor(object sender,RoutedEventArgs e){
        panel?.Close();
        ShowTray(sender,e);
        showMemory?.Invoke();
    }
    Action? showMemory;
    void ShowTray(object sender,RoutedEventArgs e){
        if(panel!=null){panel.Close();return;}
        var area=SystemParameters.WorkArea;
        var box=new StackPanel{Margin=new Thickness(12)};
        var pair=new StackPanel{Orientation=Orientation.Horizontal};
        var w=new Window{ShowInTaskbar=false,Topmost=true,WindowStyle=WindowStyle.None,ResizeMode=ResizeMode.NoResize,
            SizeToContent=SizeToContent.Height,MaxHeight=area.Height-20,Width=Math.Min(412,area.Width-20),Foreground=Brushes.White,FontSize=13,
            Background=new LinearGradientBrush(Color.FromRgb(66,34,134),Color.FromRgb(9,4,41),62),
            Content=new ScrollViewer{Content=pair,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}};
        var normalWidth=w.Width;
        var left=new Border{Width=396,Background=new LinearGradientBrush(Color.FromRgb(50,21,119),Color.FromRgb(8,3,44),68),CornerRadius=new CornerRadius(15),Visibility=Visibility.Collapsed};
        pair.Children.Add(left);pair.Children.Add(box);
        box.Width=normalWidth-42;
        extraMode=-1;storage=default;
        received=sent=default;networkMode=false;traffic.Clear();adapters.Clear();
        expanded=false;previousSample=null;top.Clear();collecting=false;requestId++;kernelSeries.Clear();
        panel=w;lastCpu=null;totals.Clear();lastTime=0;cpuSeries.Clear();memorySeries.Clear();
        void Restore(){Show();WindowState=WindowState.Normal;Activate();}
        void ExitTo(Action action){w.Close();action();}
        Button Card(Panel parent,object content,Action click){
            var b=new Button{Content=content,HorizontalContentAlignment=HorizontalAlignment.Stretch,Padding=new Thickness(12,10,12,10)};
            b.Click+=(_,_)=>click();parent.Children.Add(b);return b;
        }
        health=new TextBlock{FontWeight=FontWeights.SemiBold,FontSize=18,Margin=new Thickness(12,8,12,15)};
        diskHistory.Clear();batteryHistory.Clear();
        var header=new StackPanel{Orientation=Orientation.Horizontal};
        scoreLabel=new TextBlock{FontSize=31,FontWeight=FontWeights.Bold,Margin=new Thickness(10,0,0,0),ToolTip="Klar-poeng basert på CPU, minne og lagring"};
        header.Children.Add(scoreLabel);header.Children.Add(health);box.Children.Add(header);
        if(availableRelease!=null)Card(box,"Oppdater Klar til "+availableRelease,()=>ExitTo(()=>{Restore();CheckKlar(this,e);}));
        box.Children.Add(new TextBlock{Text=$"{Environment.ProcessorCount} logiske kjerner    ·    Oppetid {TimeSpan.FromMilliseconds(Environment.TickCount64).TotalHours:0} t",
            Margin=new Thickness(12,0,0,10),Foreground=Brushes.Lavender});
        engineLabel=new TextBlock{Text=Antivirus.LoadStatus};
        Card(box,engineLabel,()=>ExitTo(()=>Security(this,e)));
        defenderLabel=new TextBlock{Text="◇   "+defenderStatus};
        Card(box,defenderLabel,()=>ExitTo(()=>Security(this,e)));
        var cards=new Button[6];
        var tiles=new UniformGrid{Columns=2};
        box.Children.Add(tiles);
        var graphTitle=new TextBlock{Margin=new Thickness(12,8,12,2),FontWeight=FontWeights.SemiBold};
        void Align(){
            w.Left=area.Right-w.Width-10;
            w.Top=Math.Max(area.Top+10,area.Bottom-w.ActualHeight-10);
        }
        void Expand(bool show){
            bool wide=area.Width>=normalWidth+420;
            expanded=show;
            if(!show)extraMode=-1;
            networkMode &= show;
            if(networkMode || extraMode>=0){requestId++;previousSample=null;collecting=false;top.Clear();}
            foreach(var i in Enumerable.Range(0,6)){
                bool selected=show && (extraMode>=0?i==extraMode:networkMode?i==4:i==(memoryChart?1:3));
                var card=cards[i];
                if(SystemParameters.ClientAreaAnimation && selected && show){
                    var zoom=new ScaleTransform();
                    card.RenderTransformOrigin=new Point(.5,.5);card.RenderTransform=zoom;
                    var pop=new DoubleAnimation(.955,1,TimeSpan.FromMilliseconds(260)){EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}};
                    zoom.BeginAnimation(ScaleTransform.ScaleXProperty,pop);zoom.BeginAnimation(ScaleTransform.ScaleYProperty,pop);
                }
                cards[i].Background=selected?new LinearGradientBrush(Color.FromRgb(84,51,180),Color.FromRgb(49,29,122),25):new SolidColorBrush(Color.FromArgb(33,255,255,255));
                cards[i].BorderBrush=selected?Brushes.MediumSlateBlue:new SolidColorBrush(Color.FromArgb(32,255,255,255));
            }
            left.Visibility=show?Visibility.Visible:Visibility.Collapsed;
            box.Visibility=show&&!wide?Visibility.Collapsed:Visibility.Visible;
            left.Width=wide?396:normalWidth-20;
            w.Width=normalWidth+(wide&&show?396:0);
            if(extraMode>=0){
                left.Child=MakeExtra(()=>Expand(false),action=>ExitTo(action),()=>{Restore();Lens(this,e);},()=>{Restore();Cleanup(this,e);});
                RevealPanel(left);UpdateExtra();
                if(extraMode==5)RefreshVolumes();
                if(extraMode==2){sensorText="";RefreshSensors();}
            }else if(show){left.Child=details;ShowConsumers();RevealPanel(left);RevealPlot();UpdateConsumers();}
            else{requestId++;previousSample=null;top.Clear();collecting=false;}
            Align();
        }
        SetupDetails(()=>Expand(false),()=>ExitTo(()=>{if(networkMode)Open("ms-settings:network-status");else Performance(this,e);}));
        left.Child=details;
        w.SizeChanged+=(_,_)=>Align();
        void ChartMode(bool memory,bool clicked=true){
            bool same=extraMode<0&&!networkMode&&memoryChart==memory;
            extraMode=-1;
            networkMode=false;
            memoryChart=memory;graphTitle.Text=memory?"Minne i bruk":"CPU-belastning";
            var h=memory?memorySeries:cpuSeries;
            chart.Points=Curve(h,312,52);
            chart.Stroke=memory?Brushes.Aquamarine:Brushes.Plum;Fade(chart);
            Expand(clicked&&(!expanded||!same));
        }
        void Extra(int index){
            bool show=extraMode!=index;
            networkMode=false;extraMode=index;
            Expand(show);
        }
        Action[] actions=[
            ()=>Extra(0),()=>ChartMode(true),()=>Extra(2),()=>ChartMode(false),
            ()=>{bool show=!networkMode;extraMode=-1;networkMode=show;Expand(show);},()=>Extra(5)];
        string[] titles=["Lagring","Minne","Batteri","CPU","Nettverk","Enheter"];
        string[] glyphs=["\uEDA2","\uE964","\uE83F","\uE950","\uE701","\uE88E"];
        Brush[] accents=[Brushes.CornflowerBlue,Brushes.Aquamarine,Brushes.LightPink,Brushes.Plum,Brushes.DeepSkyBlue,Brushes.White];
        foreach(int i in new[]{3,1,0,2,4,5}){
            var content=new StackPanel();
            var row=new StackPanel{Orientation=Orientation.Horizontal};
            var icon=Medal(new[]{6,4,1,8,5,7}[i],glyphs[i],23);
            if(i<4)indicators[i]=(Image)icon.Children[0];
            row.Children.Add(icon);
            row.Children.Add(new TextBlock{Text=titles[i],FontSize=14,FontWeight=FontWeights.SemiBold});
            content.Children.Add(row);
            metrics[i]=new TextBlock{Text="Måler …",Opacity=.78,Margin=new Thickness(0,5,0,0),TextWrapping=TextWrapping.Wrap};
            metrics[i].FontSize=15;metrics[i].FontWeight=FontWeights.SemiBold;metrics[i].Opacity=.95;
            content.Children.Add(metrics[i]);
            if(i!=5){
                traces[i]=new Polyline{Stroke=accents[i],StrokeThickness=1.7,Width=135,Height=22,Margin=new Thickness(0,6,0,0)};
                content.Children.Add(traces[i]);
            }
            cards[i]=Card(tiles,content,actions[i]);
            cards[i].VerticalContentAlignment=VerticalAlignment.Top;
            cards[i].MouseEnter+= (sender,_)=>{
                if(sender is Button card && SystemParameters.ClientAreaAnimation){
                    card.RenderTransformOrigin=new Point(.5,.5);
                    var zoom=new ScaleTransform();card.RenderTransform=zoom;
                    var lift=new DoubleAnimation(1,1.018,TimeSpan.FromMilliseconds(145)){EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}};
                    zoom.BeginAnimation(ScaleTransform.ScaleXProperty,lift);
                    zoom.BeginAnimation(ScaleTransform.ScaleYProperty,lift);
                }
            };
            cards[i].MouseLeave+=(sender,_)=>{
                if(sender is Button card && card.RenderTransform is ScaleTransform zoom && !zoom.IsFrozen){
                    var settle=new DoubleAnimation(1,TimeSpan.FromMilliseconds(140));
                    zoom.BeginAnimation(ScaleTransform.ScaleXProperty,settle);
                    zoom.BeginAnimation(ScaleTransform.ScaleYProperty,settle);
                }
            };
            if(SystemParameters.ClientAreaAnimation){
                var shift=new TranslateTransform();
                cards[i].RenderTransform=shift;
                var rise=new DoubleAnimation(9,0,TimeSpan.FromMilliseconds(250)){
                    BeginTime=TimeSpan.FromMilliseconds(25*tiles.Children.Count),EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}};
                shift.BeginAnimation(TranslateTransform.YProperty,rise);
            }
        }
        box.Children.Add(MakePreview());
        box.Children.Add(graphTitle);
        var graph=new Canvas{Width=312,Height=56,Background=new SolidColorBrush(Color.FromArgb(23,255,255,255))};
        for(int y=2;y<=52;y+=10)graph.Children.Add(new Line{X1=0,X2=312,Y1=y,Y2=y,Stroke=Brushes.White,Opacity=.11});
        chart=new Polyline{StrokeThickness=1.7};
        graph.Children.Add(chart);ChartMode(false,false);showMemory=()=>ChartMode(true);
        Card(box,graph,()=>ChartMode(memoryChart));
        var activityRow=new DockPanel();
        stopTask=Card(activityRow,"Stopp",StopActivity);
        DockPanel.SetDock(stopTask,Dock.Right);
        activityTitle=new TextBlock{Margin=new Thickness(12,8,12,1),FontSize=15,FontWeight=FontWeights.SemiBold};
        activityRow.Children.Add(activityTitle);box.Children.Add(activityRow);
        tip=new TextBlock{TextWrapping=TextWrapping.Wrap};
        Card(box,tip,()=>ExitTo(()=>{
            Restore();if(job!=null||report!=null)return;
            switch(advice){case 1:Lens(this,e);break;case 2:case 3:Performance(this,e);break;case 4:Open("ms-settings:powersleep");break;default:Start(this,e);break;}
        }));
        var footer=new UniformGrid{Columns=2};box.Children.Add(footer);
        Card(footer,"Åpne Klar",()=>ExitTo(Restore));Card(footer,"Avslutt Klar",()=>ExitTo(Close));
        w.Loaded+=(_,_)=>{w.Left=area.Right-w.ActualWidth-10;w.Top=area.Bottom-w.ActualHeight-10;Fade(box);};
        w.Deactivated+=(_,_)=>{if(w.IsVisible)w.Close();};
        w.Closed+=(_,_)=>{requestId++;expanded=false;extraMode=-1;panel=null;showMemory=null;RefreshTimer();};
        w.KeyDown+=(_,k)=>{if(k.Key==System.Windows.Input.Key.Escape)w.Close();};
        ReadPanel();w.Show();RevealPanel(box);w.Activate();RefreshTimer();
    }
}
