import SwiftUI

struct Prism:View {
    let kind:Int
    let symbol:String
    var size:CGFloat=25
    static let colors:[UInt32]=[0xc349eb,0x79c646,0xf339a6,0xff8913,0x008bfb,0x02c7bb,0x973afa,0x2195ee,0xa35aef,0x5f81fe]
    static let masks:[UInt32]=[1,0,2,2,2,3,1,3,1,1]
    static let faces:[NSImage]=colors.enumerated().map{i,c in
        let n=128
        var raw=[UInt8](repeating:0,count:n*n*4)
        let length=raw.count
        guard klar_badge(&raw,UInt(length),UInt(n),c,masks[i])==1,
              let provider=CGDataProvider(data:Data(raw) as CFData),
              let image=CGImage(width:n,height:n,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:n*4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:[.byteOrder32Little,CGBitmapInfo(rawValue:CGImageAlphaInfo.premultipliedFirst.rawValue)],provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent) else{return NSImage()}
        return NSImage(cgImage:image,size:NSSize(width:n,height:n))
    }
    var body:some View {
        Image(nsImage:Self.faces[kind]).resizable().frame(width:size,height:size)
            .overlay{Image(systemName:symbol).font(.system(size:size*0.45,weight:.bold)).foregroundStyle(.white.gradient).shadow(color:.black.opacity(0.3),radius:size*0.035,y:size*0.065).offset(y:-size*0.035)}
            .shadow(color:Color(Int(Self.colors[kind])).opacity(0.22),radius:size*0.18,y:size*0.08)
    }
}
