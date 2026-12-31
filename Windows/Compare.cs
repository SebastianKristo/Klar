using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace KlarWin;
public partial class Main {
    void AddFolder(object sender,RoutedEventArgs e){
        if(job!=null||moving||report==null)return;
        var picker=new Microsoft.Win32.OpenFolderDialog{Title="Legg til mapper og skann hele utvalget på nytt",Multiselect=true};
        if(picker.ShowDialog(this)!=true)return;
        var selection=Scan.Roots(roots.Concat(picker.FolderNames));
        if(selection.SequenceEqual(roots,StringComparer.OrdinalIgnoreCase)){
            Status.Text="Mappen er allerede med i skanningen.";return;
        }
        _=Run(selection[0],false,false,selection);
    }
    void Compare(object sender,RoutedEventArgs e){
        if(moving||report==null||Files.SelectedItem is not Finding file)return;
        var item=report.Items.FirstOrDefault(x=>x.Path==file.Path&&x.Reference!=null);
        if(item?.Reference==null)return;
        bool similar=item.Similar!=null;
        var first=report.Items.FirstOrDefault(f=>f.Path==item.Reference);
        if(first==null)return;
        var box=new StackPanel{Margin=new Thickness(20)};
        var dialog=new Window{Owner=this,Title="Sammenlign filer",Width=Math.Min(720,SystemParameters.WorkArea.Width-28),
            SizeToContent=SizeToContent.Height,MaxHeight=SystemParameters.WorkArea.Height-28,WindowStartupLocation=WindowStartupLocation.CenterOwner,
            Background=new LinearGradientBrush(Color.FromRgb(69,30,134),Color.FromRgb(17,10,56),52),Foreground=Brushes.White,FontSize=14,
            Content=new ScrollViewer{Content=box,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}};
        box.Children.Add(new TextBlock{Text=similar?"Lignende bilder":"Identiske ved skanning",FontSize=23,FontWeight=FontWeights.SemiBold,Margin=new Thickness(5,0,5,15)});
        var pair=new System.Windows.Controls.Primitives.UniformGrid{Columns=2};box.Children.Add(pair);
        void FileCard(Finding entry,string label,Brush tint){
            var path=entry.Path;
            var info=new StackPanel{Margin=new Thickness(14)};
            info.Children.Add(new TextBlock{Text=label,Foreground=tint,FontWeight=FontWeights.SemiBold});
            if(Scan.PhotoType(entry)){
                var preview=new Image{Height=180,Stretch=Stretch.Uniform,Margin=new Thickness(0,12,0,0)};
                info.Children.Add(preview);
                preview.Loaded+=async (_,_)=>{
                    var source=await System.Threading.Tasks.Task.Run(()=>Photos.Decode(entry,540));
                    if(!preview.IsLoaded)return;
                    if(source==null){preview.Visibility=Visibility.Collapsed;return;}
                    preview.Source=source;Fade(preview);
                };
            }
            info.Children.Add(new TextBlock{Text=Path.GetFileName(path),TextWrapping=TextWrapping.Wrap,FontSize=16,Margin=new Thickness(0,16,0,6)});
            info.Children.Add(new TextBlock{Text=Scan.Bytes(entry.Size),FontSize=20});
            info.Children.Add(new TextBlock{Text=Path.GetDirectoryName(path),TextWrapping=TextWrapping.Wrap,Opacity=.78,Margin=new Thickness(0,12,0,14)});
            var reveal=new Button{Content="Vis i Utforsker"};
            reveal.Click+=(_,_)=>Open(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),"/select,\""+path+"\"");
            info.Children.Add(reveal);
            pair.Children.Add(new Border{Margin=new Thickness(5),Background=new SolidColorBrush(Color.FromArgb(24,255,255,255)),CornerRadius=new CornerRadius(16),BorderBrush=tint,BorderThickness=new Thickness(.6),Child=info});
        }
        FileCard(first,similar?"Referanse":"Original",Brushes.Aquamarine);FileCard(item,similar?"Mulig treff":"Kopi",Brushes.Plum);
        box.Children.Add(new TextBlock{Text=similar?"Visuell likhet er ingen garanti for identisk innhold. Se etter detaljer du vil beholde.":"Klar sammenligner innholdet på nytt før kopien flyttes.",Opacity=.75,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(6,14,6,10)});
        var close=new Button{Content="Lukk",IsCancel=true,HorizontalAlignment=HorizontalAlignment.Right};box.Children.Add(close);
        dialog.Loaded+=(_,_)=>Fade(box);dialog.ShowDialog();
    }
}
