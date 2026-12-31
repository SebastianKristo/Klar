using System;
using System.IO;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Media.Animation;
using System.Threading.Tasks;

namespace KlarWin;
public partial class Main {
    static readonly string welcomePath=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"Klar","welcome32");
    static readonly uint[] shades=[0xc349eb,0x79c646,0xf339a6,0xff8913,0x008bfb,0x02c7bb,0x973afa,0x2195ee,0xa35aef,0x5f81fe];
    static readonly uint[] masks=[1,0,2,2,2,3,1,3,1,1];
    static readonly BitmapSource?[] faces=new BitmapSource?[10];
    static BitmapSource Face(int kind){
        if(faces[kind] is BitmapSource saved)return saved;
        var image=BitmapSource.Create(128,128,96,96,PixelFormats.Pbgra32,null,Native.Badge(shades[kind],masks[kind]),512);
        image.Freeze();return faces[kind]=image;
    }
    static Grid Medal(int kind,string glyph,int size=25){
        var g=new Grid{Width=size,Height=size,Margin=new Thickness(0,0,9,0)};
        g.Children.Add(new Image{Source=Face(kind)});
        g.Children.Add(new TextBlock{FontFamily=new FontFamily("Segoe MDL2 Assets"),Text=glyph,FontSize=size*.48,Foreground=Brushes.White,HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center});
        return g;
    }
    void NavigationArt(){
        string[] symbols=["\uE770","\uE74D","\uEA18","\uE945","\uE71D","\uE8B7","\uE721","\uEDA2"];
        int index=0;
        foreach(var b in Modules.Children.OfType<Button>()){
            var row=new StackPanel{Orientation=Orientation.Horizontal};
            row.Children.Add(Medal(index,symbols[index]));
            var name=b.Content.ToString()!.Split('　').Last().Trim();
            System.Windows.Automation.AutomationProperties.SetName(b,name);
            row.Children.Add(new TextBlock{Text=name});b.Content=row;
            b.Padding=new Thickness(12,6,10,6);index++;
        }
    }
    void Welcome(object sender,RoutedEventArgs args){
        if(job!=null || moving)return;
        var stack=new StackPanel{Margin=new Thickness(25)};
        var dialog=new Window{Title="Kom i gang med Klar",Owner=this,ShowInTaskbar=false,Width=605,Height=Math.Min(580,SystemParameters.WorkArea.Height),ResizeMode=ResizeMode.NoResize,WindowStartupLocation=WindowStartupLocation.CenterOwner,
            Background=new LinearGradientBrush(Color.FromRgb(22,72,151),Color.FromRgb(23,8,68),54),Foreground=Brushes.White,
            Content=new ScrollViewer{Content=stack,VerticalScrollBarVisibility=ScrollBarVisibility.Auto}};
        void Header(string text,int font)=>stack.Children.Add(new TextBlock{Text=text,FontSize=font,FontWeight=FontWeights.SemiBold,Margin=new Thickness(4,6,0,10)});
        void Option(int kind,string symbol,string title,string body,string action,Func<Task<string>>? run){
            var line=new DockPanel{Margin=new Thickness(10)};
            line.Children.Add(Medal(kind,symbol,37));
            var text=new TextBlock{Text=body,Opacity=.82,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(0,3,6,0)};
            if(run!=null){
                var b=new Button{Content=action,VerticalAlignment=VerticalAlignment.Center};
                b.Click+=async(_,_)=>{
                    b.IsEnabled=false;
                    try{var result=await run();if(result.Length>0)text.Text=result;}
                    catch(Exception ex){text.Text=ex.Message;}
                    finally{b.IsEnabled=true;}
                };
                DockPanel.SetDock(b,Dock.Right);line.Children.Add(b);
            }
            var copy=new StackPanel{VerticalAlignment=VerticalAlignment.Center};
            copy.Children.Add(new TextBlock{Text=title,FontWeight=FontWeights.SemiBold,FontSize=15});copy.Children.Add(text);line.Children.Add(copy);
            stack.Children.Add(new Border{Background=new SolidColorBrush(Color.FromArgb(35,255,255,255)),CornerRadius=new CornerRadius(15),Margin=new Thickness(0,3,0,3),Child=line});
        }
        Task<string> Test(string folder)=>Task.Run(()=>{
            try{using var it=Directory.EnumerateFileSystemEntries(folder).GetEnumerator();it.MoveNext();return "Kan leses · "+folder;}
            catch(UnauthorizedAccessException){return "Tilgang nektet. Sjekk rettighetene i Filutforsker.";}
            catch(IOException){return "Mappen er ikke tilgjengelig.";}
        });
        Header("Velkommen til Klar",29);
        Header("Nødvendig for filsøk",16);
        Option(4,"\uE896","Nedlastinger","Smart pleie må kunne lese Nedlastinger. Testen endrer ingen filer.","Test tilgang",()=>Test(Downloads()));
        Option(5,"\uE8B7","Egne mapper","Klar trenger lesetilgang til mappene du skanner. Velg dem i Mine filer.","Test mappe",()=>{
            var pick=new Microsoft.Win32.OpenFolderDialog{Title="Test lesetilgang"};
            return pick.ShowDialog(dialog)==true?Test(pick.FolderName):Task.FromResult("");
        });
        Header("Valgfritt for tilleggsfunksjoner",16);
        Option(2,"\uEA18","Windows-sikkerhet","Du velger selv hvilke kontroller du vil kjøre i Windows-sikkerhet.","Åpne",()=>{Security(this,args);return Task.FromResult("");});
        Option(3,"\uE964","Systemets filbuffer","Windows ber om administratorgodkjenning når du velger å tømme systemets filbuffer. Vanlig skanning trenger ikke dette.","",null);
        var finish=new Button{Content="Åpne Klar",IsDefault=true,HorizontalAlignment=HorizontalAlignment.Right,Margin=new Thickness(0,12,0,0)};
        finish.Click+=(_,_)=>dialog.Close();stack.Children.Add(finish);
        dialog.Loaded+=(_,_)=>RevealPanel(stack);
        dialog.ShowDialog();
        try{Directory.CreateDirectory(Path.GetDirectoryName(welcomePath)!);File.WriteAllText(welcomePath,"1");}
        catch(Exception ex)when(ex is UnauthorizedAccessException or IOException){Status.Text="Kunne ikke lagre oppsettsstatus.";}
    }
    static void RevealPanel(UIElement view){
        if(!SystemParameters.ClientAreaAnimation)return;
        var travel=new TranslateTransform();view.RenderTransform=travel;
        var ease=new CubicEase{EasingMode=EasingMode.EaseOut};
        travel.BeginAnimation(TranslateTransform.XProperty,new DoubleAnimation(18,0,TimeSpan.FromMilliseconds(245)){EasingFunction=ease});
        view.BeginAnimation(OpacityProperty,new DoubleAnimation(0,1,TimeSpan.FromMilliseconds(180)){EasingFunction=ease});
    }
}
