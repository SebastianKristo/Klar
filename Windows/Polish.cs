using System;
using System.Diagnostics;
using System.Windows;
using System.Windows.Input;
using System.Windows.Media;
using System.Media;

namespace KlarWin;
public partial class Main {
    readonly Stopwatch sweep=new();
    SoundPlayer? player;
    void Play(string name){
        if(Sound.IsChecked!=true)return;
        try{
            var resource=Application.GetResourceStream(new Uri("Sounds/"+name+".wav",UriKind.Relative));
            if(resource==null)return;
            player?.Dispose();
            player=new SoundPlayer(resource.Stream);
            player.Play();
        }catch(Exception ex)when(ex is InvalidOperationException or System.IO.IOException or TimeoutException){}
    }
    void PaintBlade(double dx){
        var x=175+117*dx;var y=110-41*dx*dx;
        Rod.X2=x;Rod.Y2=y;
        foreach(var line in new[]{Blade,Edge}){
            line.X1=x-15*dx;line.Y1=y-47;line.X2=x+15*dx;line.Y2=y+47;
        }
    }
    void Polish(object? sender=null,MouseEventArgs? args=null){
        if(sweep.IsRunning)return;
        PaintBlade(1);
        if(!SystemParameters.ClientAreaAnimation)return;
        sweep.Restart();CompositionTarget.Rendering+=TickBlade;
    }
    void TickBlade(object? sender,EventArgs e){
        double t=sweep.Elapsed.TotalSeconds/1.85;
        if(!IsVisible||!Intro.IsVisible||!SystemParameters.ClientAreaAnimation||(t>=1 && job==null)){
            CompositionTarget.Rendering-=TickBlade;sweep.Reset();PaintBlade(1);return;
        }
        PaintBlade(Math.Cos(t*Math.PI*2));
    }
}
