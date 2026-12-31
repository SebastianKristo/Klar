using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace KlarWin;
public partial class Main {
    int extraMode=-1,charge,remaining;
    string source="";
    Native.Capacity storage;
    TextBlock reading=null!,caption=null!,summary=null!,note=null!,firstValue=null!,secondValue=null!;
    Ellipse dial=null!;
    StackPanel volumes=null!;
    bool pendingVolumes;
    double lastLevel;
    string lastDevices="";
    static TextBlock LabelLine(string text,double size=14)=>new(){
        Text=text,FontSize=size,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,5,0,5)
    };
    static Button Shortcut(string name,Action click){
        var button=new Button{Content=name,HorizontalContentAlignment=HorizontalAlignment.Left,Padding=new Thickness(14)};
        button.Click+=(_,_)=>click();
        return button;
    }
    StackPanel MakeExtra(Action close,Action<Action> exit,Action lens,Action cleanup){
        var box=new StackPanel{Margin=new Thickness(18)};
        var heading=new DockPanel();
        var x=Shortcut("×",close);x.Padding=new Thickness(8,3,8,3);x.ToolTip="Lukk detaljer";
        DockPanel.SetDock(x,Dock.Right);heading.Children.Add(x);
        var title=LabelLine(extraMode==0?"Lagring":extraMode==2?"Batteri og sensorer":"Tilkoblede enheter",18);
        title.FontWeight=FontWeights.SemiBold;heading.Children.Add(title);box.Children.Add(heading);
        if(extraMode==5){
            lastDevices="";
            volumes=new StackPanel();
            volumes.Children.Add(LabelLine("Henter diskinformasjon …"));
            box.Children.Add(new ScrollViewer{Content=volumes,MaxHeight=390,VerticalScrollBarVisibility=ScrollBarVisibility.Auto,Margin=new Thickness(0,12,0,14)});
            box.Children.Add(Shortcut("Åpne Denne PC-en  ↗",()=>exit(()=>Open(System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),"shell:MyComputerFolder"))));
        }else{
            bool disk=extraMode==0;
            var header=new DockPanel{Margin=new Thickness(0,18,0,22)};
            var gauge=new Grid{Width=168,Height=168,Margin=new Thickness(4,0,18,0)};
            var tint=new LinearGradientBrush(disk?Colors.SkyBlue:Colors.Aquamarine,disk?Colors.HotPink:Colors.DodgerBlue,68);
            if(disk)tint.GradientStops.Add(new GradientStop(Colors.MediumPurple,.5));
            gauge.Children.Add(new Ellipse{StrokeThickness=13,Stroke=new SolidColorBrush(Color.FromArgb(28,255,255,255))});
            dial=new Ellipse{Stroke=tint,StrokeThickness=13,StrokeDashCap=PenLineCap.Round,RenderTransformOrigin=new Point(.5,.5),RenderTransform=new RotateTransform(-90)};
            lastLevel=-1;
            gauge.Children.Add(dial);
            var center=new StackPanel{VerticalAlignment=VerticalAlignment.Center,HorizontalAlignment=HorizontalAlignment.Center};
            reading=LabelLine("",21);reading.FontWeight=FontWeights.SemiBold;reading.TextAlignment=TextAlignment.Center;
            center.Children.Add(reading);
            caption=LabelLine("",13);caption.TextAlignment=TextAlignment.Center;caption.Opacity=.75;center.Children.Add(caption);
            gauge.Children.Add(center);header.Children.Add(gauge);
            summary=LabelLine("",14);summary.LineHeight=21;summary.FontWeight=FontWeights.SemiBold;
            header.Children.Add(summary);box.Children.Add(header);
            var row=new System.Windows.Controls.Primitives.UniformGrid{Columns=2};
            firstValue=LabelLine("");secondValue=LabelLine("");
            foreach(var cell in new[]{firstValue,secondValue}){
                cell.LineHeight=21;
                var color=cell==firstValue?Colors.Aquamarine:Colors.Plum;
                row.Children.Add(new Border{Child=cell,Padding=new Thickness(12),Margin=new Thickness(3),CornerRadius=new CornerRadius(14),
                    Background=new LinearGradientBrush(Color.FromArgb(49,color.R,color.G,color.B),Color.FromArgb(12,255,255,255),48)});
            }
            box.Children.Add(row);
            note=LabelLine("",13);note.Opacity=.82;note.Margin=new Thickness(5,14,5,18);box.Children.Add(note);
            if(disk){
                box.Children.Add(Shortcut("✦   Opprydding i midlertidige filer",()=>exit(cleanup)));
                box.Children.Add(Shortcut("◌   Åpne Plasslinse",()=>exit(lens)));
            }
            box.Children.Add(Shortcut(disk?"Lagringsinnstillinger  ↗":"Strøminnstillinger  ↗",()=>exit(()=>Open(disk?"ms-settings:storagesense":"ms-settings:powersleep"))));
        }
        if(SystemParameters.ClientAreaAnimation){
            Fade(box);
            var t=new TranslateTransform();box.RenderTransform=t;
            t.BeginAnimation(TranslateTransform.XProperty,new DoubleAnimation(20,0,TimeSpan.FromMilliseconds(320)){EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}});
        }
        return box;
    }
    void SetLevel(double fraction){
        if(fraction==lastLevel)return;
        const double length=155*Math.PI/13;
        dial.StrokeDashArray=new DoubleCollection{length,2*length};
        double offset=length*(1-fraction);
        dial.StrokeDashOffset=offset;
        if(SystemParameters.ClientAreaAnimation){
            dial.BeginAnimation(Shape.StrokeDashOffsetProperty,new DoubleAnimation(length*(1-Math.Max(0,lastLevel)),offset,TimeSpan.FromMilliseconds(lastLevel<0?640:230)){
                EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut},FillBehavior=FillBehavior.Stop});
        }
        lastLevel=fraction;
    }
    void UpdateExtra(){
        if(extraMode==0){
            var s=storage;
            SetLevel(s.Fraction);
            if(s.Total==0){
                reading.Text="—";caption.Text="Ukjent";
                summary.Text="Diskdata er utilgjengelige";firstValue.Text=secondValue.Text=note.Text="";return;
            }
            reading.Text=Scan.Bytes(s.Free);caption.Text="ledig";
            summary.Text=$"{s.Fraction:P0} i bruk\n{Scan.Bytes(s.Used)}\n\nKapasitet\n{Scan.Bytes(s.Total)}";
            firstValue.Text=(s.Change<0?"−":s.Change>0?"+":"")+Scan.Bytes(Math.Abs(s.Change))+"\nEndring i ledig plass";
            secondValue.Text=Scan.Bytes(s.Minimum)+"\nMinst ledig";
            note.Text="Målt siden menyen ble åpnet. Alle programmer kan påvirke tallene."+
                (s.Deficit>0?$"\n\nFrigjør {Scan.Bytes(s.Deficit)} for å nå 10 % ledig plass.":"");
        }else if(extraMode==2){
            SetLevel(Math.Max(0,charge)/100.0);
            reading.Text=charge<0?"—":charge+" %";
            caption.Text="Batterinivå";
            summary.Text=source;
            firstValue.Text="Tid igjen\n"+(remaining<0?"Ukjent":$"{remaining/3600} t {remaining/60%60} min");
            var time=TimeSpan.FromMilliseconds(Environment.TickCount64);
            secondValue.Text=$"Oppetid\n{time.Days} d {time.Hours} t";
            note.Text=(sensorText.Length>0?sensorText+"\n\n":"")+(charge<0?"Windows rapporterer ingen batterimåling.":"Gjenværende tid er et anslag fra Windows og avhenger av belastningen.");
        }
    }
    record Volume(string Path,string Description,Native.Capacity Stats);
    static List<Volume> ReadVolumes(){
        var results=new List<Volume>();
        foreach(var d in DriveInfo.GetDrives().Where(d=>d.DriveType==DriveType.Removable)){
            Native.Capacity stats=default;
            var label=d.Name;
            try{
                if(d.IsReady){
                    label+="  "+d.VolumeLabel+"  ·  "+d.DriveFormat;
                    Native.klar_capacity(ref stats,d.AvailableFreeSpace,d.TotalSize);
                }
            }catch(Exception e)when(e is IOException or UnauthorizedAccessException){}
            results.Add(new Volume(d.Name,label,stats));
        }
        return results;
    }
    async void RefreshVolumes(){
        if(pendingVolumes)return;
        pendingVolumes=true;
        var owner=volumes;
        try{
            var items=await Task.Run(ReadVolumes);
            if(extraMode!=5||owner!=volumes)return;
            metrics[5].Text=items.Count+" flyttbare disker";
            string key="ok"+string.Join("|",items.Select(v=>$"{v.Description}:{v.Stats.Free}:{v.Stats.Total}"));
            if(key==lastDevices)return;
            lastDevices=key;
            owner.Children.Clear();
            if(items.Count==0)owner.Children.Add(LabelLine("Ingen flyttbare disker funnet. Windows kan vise eksterne SSD-er som faste disker under Denne PC-en."));
            foreach(var v in items){
                var card=new StackPanel();
                var name=LabelLine(v.Description,15);name.FontWeight=FontWeights.SemiBold;card.Children.Add(name);
                if(v.Stats.Total>0){
                    card.Children.Add(new ProgressBar{Value=v.Stats.Fraction,Maximum=1,Height=7,Foreground=v.Stats.Deficit>0?Brushes.Orange:Brushes.Aquamarine});
                    card.Children.Add(LabelLine($"{Scan.Bytes(v.Stats.Free)} ledig av {Scan.Bytes(v.Stats.Total)}"));
                    card.Children.Add(Shortcut("Vis i Utforsker  ↗",()=>{panel?.Close();Open(System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),v.Path);}));
                }else card.Children.Add(LabelLine("Ingen kapasitetsdata"));
                owner.Children.Add(new Border{Child=card,Margin=new Thickness(0,5,0,5),CornerRadius=new CornerRadius(14),Padding=new Thickness(14),Background=new SolidColorBrush(Color.FromArgb(26,255,255,255))});
            }
        }catch(Exception e)when(e is IOException or UnauthorizedAccessException){
            if(owner==volumes&&extraMode==5){lastDevices="";owner.Children.Clear();owner.Children.Add(LabelLine("Kunne ikke lese diskinformasjon."));}
        }finally{pendingVolumes=false;}
    }
}
