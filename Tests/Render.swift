import AppKit
import SwiftUI
final class BoardFixture: CopyBoard {
  var count=0
  var value:Clip?
  func read() -> BoardValue { if let v=value {return .item(v)};return .ignored("") }
  func write(_ c:Clip) -> Bool {count+=1;value=c;return true}
  func clear(){count+=1;value=nil}
}
@main
struct Render {
    @MainActor static func main() throws {
        _=NSApplication.shared
        let directory=URL(fileURLWithPath:"build/previews",isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let name="local.clipshelf.render."+UUID().uuidString
        let defaults=UserDefaults(suiteName:name)!
        defer {defaults.removePersistentDomain(forName:name)}
        let m=ShelfModel(board:BoardFixture(),defaults:defaults)
        m.activate(Clip.note("Figure 3 · Color study"),isNew:true)
        m.activate(Clip.note("Export a PNG for the slides."),isNew:true)
        m.activate(Fixtures.exampleText,isNew:true)
        let photo=Fixtures.photo
        let piece=Bitmap.from(photo)!.cropping(to:CGRect(x:347,y:106,width:230,height:130))!
        m.activate(Clip.image(Bitmap.png(piece)!),isNew:true)
        m.activate(Clip.note("Figure 3\nCompare the detail at 2× and 4× zoom."),isNew:true)
        m.activate(photo,isNew:true)
        let sizes=[CGSize(width:406,height:522),CGSize(width:285,height:290),
                   CGSize(width:756,height:350),CGSize(width:730,height:313),CGSize(width:514,height:398)]
        for (i,dimensions) in sizes.enumerated() {
            m.slots = [1,2].contains(i) ? 4 : 2
            let content=ShelfView(model:m).frame(width:dimensions.width,height:dimensions.height)
                .environment(\.colorScheme,i==2 ? .dark:.light)
            let host=NSHostingView(rootView:content)
            host.frame=CGRect(origin:.zero,size:dimensions)
            host.appearance=NSAppearance(named:i==2 ? .darkAqua:.aqua)
            host.layoutSubtreeIfNeeded()
            guard let rep=NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:Int(dimensions.width)*2,
                pixelsHigh:Int(dimensions.height)*2, bitsPerSample:8, samplesPerPixel:4, hasAlpha:true,
                isPlanar:false, colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)
            else {fatalError("Missing preview")}
            rep.size=dimensions
            host.cacheDisplay(in:host.bounds,to:rep)
            let png=rep.representation(using:.png,properties:[:])!
            try png.write(to:directory.appendingPathComponent("shelf-\(i).png"))
        }
        print("Rendered five window sizes in "+directory.path)
    }
}
