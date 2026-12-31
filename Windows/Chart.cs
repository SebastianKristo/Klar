using System;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;

namespace KlarWin;
public partial class Main {
    Canvas plot=null!;
    Polygon downFill=null!,upFill=null!;
    Line guide=null!;
    TextBlock hoverValue=null!;
    Border bubble=null!;
    static Polygon Area(Color color)=>new(){
        Fill=new LinearGradientBrush(Color.FromArgb(98,color.R,color.G,color.B),Color.FromArgb(3,color.R,color.G,color.B),90),
        IsHitTestVisible=false
    };
    void SetupPlot(Canvas graph){
        plot=graph;
        plot.Background=Brushes.Transparent;
        downFill=Area(Color.FromRgb(167,147,255));upFill=Area(Colors.LightPink);
        plot.Children.Add(downFill);plot.Children.Add(upFill);
        guide=new Line{Y1=0,Y2=126,Stroke=Brushes.White,Opacity=.56,IsHitTestVisible=false};
        plot.Children.Add(guide);
        hoverValue=new TextBlock{FontSize=12,FontWeight=FontWeights.SemiBold};
        bubble=new Border{CornerRadius=new CornerRadius(9),Background=new SolidColorBrush(Color.FromArgb(235,22,10,57)),
            Padding=new Thickness(9,5,9,5),Child=hoverValue,IsHitTestVisible=false};
        Panel.SetZIndex(bubble,5);
        plot.Children.Add(bubble);
        plot.MouseMove+=(_,e)=>Inspect(e.GetPosition(plot).X);
        plot.MouseLeave+=(_,_)=>Inspect(-1);
        Inspect(-1);
    }
    void Inspect(double x){
        int slot=(int)Math.Round(x/9);
        int i=slot-40+primary.Points.Count;
        if(x<0||i<0||i>=primary.Points.Count){
            bubble.Visibility=guide.Visibility=Visibility.Collapsed;
            return;
        }
        guide.X1=guide.X2=9*slot;
        hoverValue.Text=networkMode?$"↓ {Scan.Bytes(traffic[i].rx)}/s     ↑ {Scan.Bytes(traffic[i].tx)}/s":
            memoryChart?$"Minne  {memorySeries[i]:0.#} %":$"CPU  {cpuSeries[i]:0.#} %    System  {kernelSeries[i]:0.#} %";
        bubble.Visibility=guide.Visibility=Visibility.Visible;
        bubble.Measure(new Size(double.PositiveInfinity,double.PositiveInfinity));
        Canvas.SetLeft(bubble,Math.Max(0,Math.Min(351-bubble.DesiredSize.Width,9*slot-bubble.DesiredSize.Width/2)));
        Canvas.SetTop(bubble,primary.Points[i].Y<57?92:4);
    }
    void UpdatePlot(){
        static PointCollection Fill(Polyline line){
            if(line.Visibility!=Visibility.Visible||line.Points.Count<2)return new();
            return new PointCollection(line.Points){new Point(351,126),new Point(line.Points[0].X,126)};
        }
        downFill.Points=Fill(primary);upFill.Points=Fill(secondary);
        Inspect(plot.IsMouseOver?System.Windows.Input.Mouse.GetPosition(plot).X:-1);
    }
    void RevealPlot(){
        var clip=new RectangleGeometry(new Rect(0,0,351,126));
        plot.Clip=clip;
        clip.BeginAnimation(RectangleGeometry.RectProperty,new RectAnimation(new Rect(351,0,0,126),clip.Rect,TimeSpan.FromMilliseconds(460)){
            EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}});
    }
}
