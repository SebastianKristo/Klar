using System;
using System.IO;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Runtime.InteropServices;

namespace KlarWin;
static class Photos {
    internal static BitmapSource? Decode(Finding f,int width,int height=0){
        if(!Scan.PhotoType(f))return null;
        try{
            if(!f.Unchanged())return null;
            using var stream=File.OpenRead(f.Path);
            var image=new BitmapImage();
            image.BeginInit();
            image.CacheOption=BitmapCacheOption.OnLoad;
            image.DecodePixelWidth=width;
            image.DecodePixelHeight=height;
            image.StreamSource=stream;
            image.EndInit();
            image.Freeze();
            return image;
        }catch(Exception e)when(e is IOException or UnauthorizedAccessException or InvalidOperationException or NotSupportedException or ArgumentException or FormatException or COMException){return null;}
    }
    internal static byte[]? Thumbnail(Finding f){
        var image=Decode(f,9,8);
        if(image==null)return null;
        var gray=new FormatConvertedBitmap(image,PixelFormats.Gray8,null,0);
        var pixels=new byte[72];gray.CopyPixels(pixels,9,0);
        return pixels;
    }
}
