using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Shapes;
using Path=System.IO.Path;

namespace KlarWin;
public partial class Main {
    string scanRoot="",folder="";
    int page;
    List<Node> nodes=new();
    async void Lens(object sender,RoutedEventArgs args){
        if(job!=null||moving)return;
        if(report==null){
            var picker=new Microsoft.Win32.OpenFolderDialog{Title="Velg en mappe til Plasslinse"};
            if(picker.ShowDialog(this)!=true)return;
            await Run(picker.FolderName,false,true);
            if(report==null)return;
        }
        Results.Visibility=Visibility.Collapsed;
        LensPanel.Visibility=Visibility.Visible;
        Heading.Text="Plasslinse";
        Dive(scanRoot);
    }
    void Dive(string path){
        folder=path;page=0;
        nodes=folder.Length==0
            ?roots.Select(x=>new Node(x,LensData.Children(report!.Items,x).Sum(n=>n.Bytes),true)).OrderByDescending(n=>n.Bytes).ToList()
            :LensData.Children(report!.Items,folder);
        ParentFolder.IsEnabled=folder!=scanRoot;
        Status.Text=folder.Length==0?rootTitle:folder;
        PaintLens();
    }
    void Up(object sender,RoutedEventArgs e){if(folder!=scanRoot)Dive(roots.Contains(folder,StringComparer.OrdinalIgnoreCase)?"":Path.GetDirectoryName(folder)!);}
    void BackList(object sender,RoutedEventArgs e){
        LensPanel.Visibility=Visibility.Collapsed;Results.Visibility=Visibility.Visible;
        Heading.Text="Skanneresultater";Status.Text=rootTitle;Fade(Results);
    }
    void NextPage(object sender,RoutedEventArgs e){page+=sender==Next?1:-1;PaintLens();}
    void PaintLens(){
        Field.Children.Clear();
        var shown=nodes.Skip(page*8).Take(8).ToArray();
        Prev.IsEnabled=page>0;Next.IsEnabled=(page+1)*8<nodes.Count;
        Caption.Text=$"{nodes.Count} elementer   ·   {Scan.Bytes(nodes.Sum(x=>x.Bytes))}   ·   {page+1} / {Math.Max(1,(nodes.Count+7)/8)}";
        var sizes=shown.Select(n=>n.Bytes).ToArray();
        void Place(int focus){
            var positions=Native.Layout(sizes,focus);
            for(int i=0;i<shown.Length;i++){
                var shape=(Grid)Field.Children[i];
                var d=positions[i];
                double size=d.R*1040;
                void Move(DependencyProperty key,double value){
                    if(SystemParameters.ClientAreaAnimation && shape.IsLoaded)
                        shape.BeginAnimation(key,new DoubleAnimation(value,TimeSpan.FromSeconds(.24)){EasingFunction=new CubicEase{EasingMode=EasingMode.EaseOut}});
                    else shape.SetValue(key,value);
                }
                Move(Canvas.LeftProperty,d.X*520-size/2);Move(Canvas.TopProperty,d.Y*520-size/2);
                Move(WidthProperty,size);Move(HeightProperty,size);
            }
        }
        for(int i=0;i<shown.Length;i++){
            int index=i;
            var item=shown[i];
            var bubble=new Grid{ToolTip=item.Path,Cursor=System.Windows.Input.Cursors.Hand,Focusable=true};
            var glass=new RadialGradientBrush{GradientOrigin=new Point(.28,.72),Center=new Point(.36,.56),RadiusX=.65,RadiusY=.65};
            glass.GradientStops.Add(new GradientStop(Color.FromRgb(179,117,240),0));
            glass.GradientStops.Add(new GradientStop(Color.FromRgb(83,40,176),.64));
            glass.GradientStops.Add(new GradientStop(Color.FromRgb(184,144,255),1));
            bubble.Children.Add(new Ellipse{Fill=glass,Stroke=Brushes.Lavender,StrokeThickness=1});
            var stack=new StackPanel{VerticalAlignment=VerticalAlignment.Center,Margin=new Thickness(11)};
            stack.Children.Add(new TextBlock{FontFamily=new FontFamily("Segoe MDL2 Assets"),FontSize=24,Text=item.Folder?"\uE8B7":"\uE8A5",HorizontalAlignment=HorizontalAlignment.Center});
            stack.Children.Add(new TextBlock{Text=Path.GetFileName(item.Path) is {Length:>0} name?name:item.Path,TextTrimming=TextTrimming.CharacterEllipsis,TextAlignment=TextAlignment.Center,Margin=new Thickness(0,4,0,0)});
            stack.Children.Add(new TextBlock{Text=Scan.Bytes(item.Bytes),FontSize=12,TextAlignment=TextAlignment.Center});
            bubble.Children.Add(stack);
            void Enter(){
                if(item.Folder)Dive(item.Path);
                else Open(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),"/select,\""+item.Path+"\"");
            }
            bubble.MouseLeftButtonUp+=(_,_)=>Enter();
            bubble.KeyDown+=(_,e)=>{if(e.Key==System.Windows.Input.Key.Enter)Enter();};
            bubble.MouseEnter+=(_,_)=>{if(SystemParameters.ClientAreaAnimation)Place(index);};
            bubble.MouseLeave+=(_,_)=>{if(Field.Children.Contains(bubble))Place(-1);};
            Field.Children.Add(bubble);
        }
        Place(-1);Fade(Field);
    }
}
