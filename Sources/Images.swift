import AppKit
import ImageIO
import UniformTypeIdentifiers
import PDFKit

enum Bitmap {
    static func png(_ cg:CGImage) -> Data? {
        let out = NSMutableData()
        guard let target=CGImageDestinationCreateWithData(out,UTType.png.identifier as CFString,1,nil) else {return nil}
        CGImageDestinationAddImage(target,cg,nil)
        return CGImageDestinationFinalize(target) ? out as Data : nil
    }
    static func from(_ clip:Clip, size:Int?=nil) -> CGImage? {
        let source:CGImageSource?
        if let url=clip.photoFile { source=CGImageSourceCreateWithURL(url as CFURL,nil) }
        else if let bytes=clip.items.first?.raster { source=CGImageSourceCreateWithData(bytes as CFData,nil) }
        else {return nil}
        guard let src=source else {return nil}
        guard let meta=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
              let w=meta[kCGImagePropertyPixelWidth] as? Int,
              let h=meta[kCGImagePropertyPixelHeight] as? Int, w>0,h>0 else {return nil}
        guard size != nil || Double(w)*Double(h) <= 96_000_000 else {return nil}
        if size == nil && (meta[kCGImagePropertyOrientation] as? Int ?? 1)==1 {
            return CGImageSourceCreateImageAtIndex(src,0,nil)
        }
        let options:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceThumbnailMaxPixelSize:min(max(w,h),size ?? max(w,h)),
            kCGImageSourceCreateThumbnailWithTransform:true]
        return CGImageSourceCreateThumbnailAtIndex(src,0,options as CFDictionary)
    }
    static func aspect(size:CGSize,in rect:CGRect) -> CGRect {
        if size.width<=0 || size.height<=0 || rect.isEmpty {return .zero}
        let factor=min(rect.width/size.width,rect.height/size.height)
        let w=size.width*factor, h=size.height*factor
        return CGRect(x:rect.midX-w/2,y:rect.midY-h/2,width:w,height:h)
    }
    static func pixelRect(_ selection:CGRect,in frame:CGRect,source:CGSize) -> CGRect {
        let r=selection.standardized.intersection(frame)
        guard !r.isNull && !r.isEmpty && !frame.isEmpty else {return .zero}
        let sx=source.width/frame.width, sy=source.height/frame.height
        return CGRect(x:(r.minX-frame.minX)*sx,y:(r.minY-frame.minY)*sy,
                      width:r.width*sx,height:r.height*sy).integral.intersection(CGRect(origin:.zero,size:source))
    }
}

final class Thumbnails {
    static let shared=Thumbnails()
    private let images=NSCache<NSUUID,NSImage>()
    private init(){images.totalCostLimit=80*1024*1024}
    func drop(){images.removeAllObjects()}
    func get(_ clip:Clip) -> NSImage? {
        let key=clip.revision as NSUUID
        if let cached=images.object(forKey:key) {return cached}
        if clip.isPhoto, let cg=Bitmap.from(clip,size:1536) {
            let im=NSImage(cgImage:cg,size:.zero)
            images.setObject(im,forKey:key,cost:cg.bytesPerRow*cg.height)
            return im
        }
        if clip.kind == .pdf, let data=clip.items.first?[.pdf], let pdf=PDFDocument(data:data),
           let page=pdf.page(at:0) {
            let im=page.thumbnail(of:NSSize(width:720,height:820),for:.cropBox)
            images.setObject(im,forKey:key,cost:720*820*4)
            return im
        }
        return nil
    }
}

final class ImspectBridge {
    let temp=FileManager.default.temporaryDirectory.appendingPathComponent("ClipShelf-"+UUID().uuidString,isDirectory:true)
    var onFailure: (String) -> Void = {_ in}
    func open(_ clip:Clip) {
        let fm=FileManager.default
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"local.imspect.app")
                ?? ["/Applications/Imspect.app",NSHomeDirectory()+"/Applications/Imspect.app"]
                    .first(where:{fm.fileExists(atPath:$0)}).map({URL(fileURLWithPath:$0)}) else {
            onFailure("Imspect wasn’t found in Applications.")
            return
        }
        let file:URL
        if let original=clip.photoFile {file=original}
        else {
            guard let png=clip.items.first?[.png] ?? Bitmap.from(clip).flatMap(Bitmap.png) else {
                onFailure("Couldn’t read this image.")
                return
            }
            do {
                try fm.createDirectory(at:temp,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                file=temp.appendingPathComponent("Clip-"+clip.revision.uuidString.prefix(8)+".png")
                if !fm.fileExists(atPath:file.path) {try png.write(to:file,options:.atomic)}
            } catch {onFailure("Couldn’t prepare the image for Imspect.");return}
        }
        NSWorkspace.shared.open([file],withApplicationAt:app,configuration:NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            if let error=error {DispatchQueue.main.async {self?.onFailure(error.localizedDescription)}}
        }
    }
    func clean() { try? FileManager.default.removeItem(at:temp) }
}
