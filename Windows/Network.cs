using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;

namespace KlarWin;
public partial class Main {
    bool networkMode;
    Native.Meter received,sent;
    readonly List<(long rx,long tx)> traffic=new();
    readonly List<string> adapters=new();
    TextBlock section=null!;
    Button monitorButton=null!;
    void ShowTraffic(){
        detailName.Text="Nettverk";
        primary.Stroke=Brushes.MediumPurple;
        secondary.Visibility=Visibility.Visible;
        double peak=traffic.Aggregate(1d,(max,v)=>Math.Max(max,Math.Max(v.rx,v.tx)));
        PointCollection Line(bool incoming)=>new(traffic.Select((v,i)=>new Point(9*(40-traffic.Count+i),122-118*((incoming?v.rx:v.tx)/peak))));
        primary.Points=Line(true);
        secondary.Points=Line(false);
        UpdatePlot();
        numbers.Text=traffic.Count==0?metrics[4].Text:$"↓  {Scan.Bytes(received.Rate)}/s        ↑  {Scan.Bytes(sent.Rate)}/s";
        uptime.Text=$"↓ Mottatt  ·  {Scan.Bytes(received.Total)}\nTopp {Scan.Bytes(received.Peak)}/s";
        processor.Text=$"↑ Sendt  ·  {Scan.Bytes(sent.Total)}\nTopp {Scan.Bytes(sent.Peak)}/s";
        section.Text="Tellere per nettverkskort";
        list.Children.Clear();
        foreach(var name in adapters.Take(4))
            list.Children.Add(new TextBlock{Text=name,TextTrimming=TextTrimming.CharacterEllipsis,Margin=new Thickness(4,5,4,5),ToolTip=name});
        list.Children.Add(new TextBlock{Text="Mottatt og sendt gjelder mens menyen er åpen.",Opacity=.7,TextWrapping=TextWrapping.Wrap,Margin=new Thickness(4,8,4,0)});
        monitorButton.Content="Åpne nettverksinnstillinger  ↗";
    }
}
