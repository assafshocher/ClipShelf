import AppKit
import Carbon.HIToolbox

enum Fixtures {
    static var exampleText:Clip {
        Clip.from([Payload(flavors:[NSPasteboard.PasteboardType.string.rawValue:Data("Compare the original and the cropped detail.".utf8)])])!
    }
    static var photo:Clip {
        let c=CGContext(data:nil,width:720,height:372,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red:0.045,green:0.136,blue:0.182,alpha:1)
        c.fill(CGRect(x:0,y:0,width:720,height:372))
        for i in 0...38 {
            let s=CGFloat(i)/38
            let t=s*Double.pi*1.66
            c.setStrokeColor(red:0.15+0.8*s,green:0.86,blue:0.9-0.5*s,alpha:0.88)
            c.setLineWidth(2.7)
            c.strokeEllipse(in:CGRect(x:26+470*s,y:82+47*sin(t),width:199,height:199))
        }
        return Clip.image(Bitmap.png(c.makeImage()!)!)
    }
    static var files:Clip {
        let entries=[URL(fileURLWithPath:"/Applications/Imspect.app"),URL(fileURLWithPath:"/Applications/Preview.app")]
        return Clip.from(entries.map{ Payload(flavors:[NSPasteboard.PasteboardType.fileURL.rawValue:Data($0.absoluteString.utf8)]) })!
    }
    static func testPrivatePasteboard(_ pb:NSPasteboard) -> String {
        let board=MacBoard(pb)
        if pb.name.rawValue.isEmpty || !board.write(exampleText) {return "No pasteboard service"}
        let examples=[exampleText,photo,files]
        for clip in examples {
            guard board.write(clip) else {return "Write failed • "+clip.label}
            guard case let .item(recovered)=board.read() else {return "Read failed • "+clip.label}
            if recovered.kind != clip.kind || recovered.items.count != clip.items.count {return "Type mismatch • "+clip.label}
            if clip.kind == .image && Bitmap.from(recovered)?.width != 720 {return "Image mismatch"}
            if clip.kind == .text && clip.text != recovered.text {return "Text mismatch"}
            if clip.kind == .files && clip.files.map(\.path) != recovered.files.map(\.path) {return "File path mismatch"}
        }
        let item=NSPasteboardItem()
        item.setString("Skip this synthetic secret",forType:.string)
        item.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"))
        pb.clearContents()
        guard pb.writeObjects([item]),case .ignored = board.read() else {return "Concealed flag failed"}
        board.clear()
        return "Pasteboard tests passed"
    }
}
#if CLIPSHELF_QA
@MainActor
enum QASession {
    static let pb=NSPasteboard.withUniqueName()
    static var result=""
    // Exercise the same native event decoding as a registered hot key, in
    // the isolated test app only. No keyboard events go to macOS or other apps.
    static func checkShortcut(_ key: ShelfHotKey, panel: NSPanel) {
        guard key.current == .controlOptionV else { panel.title = "Default shortcut unavailable"; return }
        var event: EventRef?
        guard CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed),
                          GetCurrentEventTime(), 0, &event) == noErr, let event = event else {
            panel.title = "Could not create local test event"
            return
        }
        func response(_ number: UInt32) -> OSStatus {
            var id = EventHotKeyID(signature: 0x43536866, id: number)
            guard SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                    MemoryLayout<EventHotKeyID>.size, &id) == noErr else { return OSStatus(paramErr) }
            return key.handle(event)
        }
        let before = pb.changeCount
        panel.orderOut(nil)
        let staleIgnored = response(0) == eventNotHandledErr && !panel.isVisible
        let shown = response(1) == noErr && panel.isVisible && before == pb.changeCount
        panel.title = staleIgnored && shown ? result + " · ⌃⌥V passed" : "Shortcut test failed"
    }
    static func model()->ShelfModel {
        let board=MacBoard(pb)
        let suite=UserDefaults(suiteName:"local.clipshelf.qa."+UUID().uuidString)!
        let m=ShelfModel(board:board,defaults:suite,disk:HistoryDisk(FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)))
        result=Fixtures.testPrivatePasteboard(pb)
        for c in [Fixtures.files,Fixtures.exampleText,Clip.note("Check the grid at 2× and 4× zoom."),Fixtures.photo] {
            _=board.write(c)
            m.sync()
        }
        return m
    }
}
#endif
