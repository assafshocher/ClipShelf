import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space=CGColorSpace(name:CGColorSpace.sRGB)!
func rgb(_ code:Int,_ a:CGFloat=1)->CGColor {
    CGColor(colorSpace:space,components:[CGFloat((code>>16)&255)/255,CGFloat((code>>8)&255)/255,CGFloat(code&255)/255,a])!
}
func icon(_ size:Int)->CGImage {
    let ctx=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    let ratio=CGFloat(size)/1024
    ctx.scaleBy(x:ratio,y:ratio)
    func rounded(_ r:CGRect,_ rad:CGFloat,_ hi:CGColor,_ lo:CGColor,shadow:Bool=false) {
        let path=CGPath(roundedRect:r,cornerWidth:rad,cornerHeight:rad,transform:nil)
        if shadow {
            ctx.saveGState()
            ctx.setShadow(offset:CGSize(width:0,height:-12*ratio),blur:20*ratio,color:rgb(0x001e33,0.28))
            ctx.addPath(path);ctx.setFillColor(lo);ctx.fillPath();ctx.restoreGState()
        }
        ctx.saveGState();ctx.addPath(path);ctx.clip()
        let gradient=CGGradient(colorsSpace:space,colors:[hi,lo] as CFArray,locations:[0,1])!
        ctx.drawLinearGradient(gradient,start:CGPoint(x:r.minX,y:r.maxY),end:CGPoint(x:r.maxX,y:r.minY),options:[])
        ctx.restoreGState()
    }
    rounded(CGRect(x:78,y:79,width:868,height:868),194,rgb(0x1cd1b2),rgb(0x03535e),shadow:true)
    rounded(CGRect(x:83,y:84,width:858,height:858),190,rgb(0x22bca5),rgb(0x064859))
    ctx.saveGState()
    ctx.translateBy(x:518,y:540);ctx.rotate(by:0.19)
    rounded(CGRect(x:-252,y:-218,width:457,height:438),46,rgb(0xffe5a1),rgb(0xffa567),shadow:true)
    ctx.restoreGState()
    ctx.saveGState()
    ctx.translateBy(x:525,y:517);ctx.rotate(by:-0.088)
    rounded(CGRect(x:-200,y:-221,width:480,height:427),49,rgb(0xffffff),rgb(0xdaf4f4),shadow:true)
    rounded(CGRect(x:-135,y:82,width:169,height:45),19,rgb(0x0c8985),rgb(0x00636b))
    rounded(CGRect(x:-135,y:-1,width:330,height:23),12,rgb(0x76bdbb),rgb(0x5296a3))
    rounded(CGRect(x:-135,y:-58,width:260,height:23),12,rgb(0x76bdbb),rgb(0x5296a3))
    ctx.restoreGState()
    let lip=CGMutablePath()
    lip.move(to:CGPoint(x:188,y:401))
    lip.addLine(to:CGPoint(x:383,y:401))
    lip.addCurve(to:CGPoint(x:447,y:353),control1:CGPoint(x:422,y:401),control2:CGPoint(x:409,y:353))
    lip.addLine(to:CGPoint(x:577,y:353))
    lip.addCurve(to:CGPoint(x:641,y:401),control1:CGPoint(x:615,y:353),control2:CGPoint(x:602,y:401))
    lip.addLine(to:CGPoint(x:836,y:401))
    lip.addLine(to:CGPoint(x:813,y:270))
    lip.addQuadCurve(to:CGPoint(x:748,y:221),control:CGPoint(x:806,y:221))
    lip.addLine(to:CGPoint(x:276,y:221))
    lip.addQuadCurve(to:CGPoint(x:211,y:270),control:CGPoint(x:218,y:221))
    lip.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset:CGSize(width:0,height:-9*ratio),blur:19*ratio,color:rgb(0x002035,0.52))
    ctx.setFillColor(rgb(0x073f51));ctx.addPath(lip);ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState();ctx.addPath(lip);ctx.clip()
    let gr=CGGradient(colorsSpace:space,colors:[rgb(0x6ff6db),rgb(0x18b7b3),rgb(0x0a9297)] as CFArray,locations:[0,0.24,1])!
    ctx.drawLinearGradient(gr,start:CGPoint(x:505,y:401),end:CGPoint(x:505,y:220),options:[])
    ctx.restoreGState()
    return ctx.makeImage()!
}
let location=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
try FileManager.default.createDirectory(at:location,withIntermediateDirectories:true)
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let file=location.appendingPathComponent("icon_\(n)x\(n)"+(scale==1 ? "" : "@2x")+".png")
        let out=CGImageDestinationCreateWithURL(file as CFURL,UTType.png.identifier as CFString,1,nil)!
        CGImageDestinationAddImage(out,icon(n*scale),nil)
        precondition(CGImageDestinationFinalize(out))
    }
}
func be32(_ n:Int) -> Data {var v=UInt32(n).bigEndian;return withUnsafeBytes(of:&v){Data($0)}}
let chunks=[("icp4",16),("icp5",32),("icp6",64),("ic07",128),("ic08",256),("ic09",512),("ic10",1024),("ic11",32),("ic12",64),("ic13",256),("ic14",512)]
var bytes=Data()
for (code,side) in chunks {
    let file=(side==1024 || side==64) ? "icon_\(side/2)x\(side/2)@2x.png" : "icon_\(side)x\(side).png"
    let png=try Data(contentsOf:location.appendingPathComponent(file))
    bytes += Data(code.utf8)+be32(png.count+8)+png
}
let icns=Data("icns".utf8)+be32(bytes.count+8)+bytes
try icns.write(to:location.deletingLastPathComponent().appendingPathComponent("ClipShelf.icns"))
