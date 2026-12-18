import Foundation
import AppKit
import SwiftUI

final class TempBoard: CopyBoard {
    private(set) var count=0
    private(set) var value=BoardValue.ignored("Empty")
    var afterRead:(()->Void)?
    func read()->BoardValue {
        let result=value
        let then=afterRead
        afterRead=nil
        then?()
        return result
    }
    @discardableResult func write(_ clip:Clip)->Bool{ value = .item(clip);count+=1;return true }
    func clear(){value = .ignored("Empty");count+=1}
    func privacy(){value = .ignored("Private copy skipped");count+=1}
}

@main
struct Checks {
    static var assertions=0
    static func test(_ value:@autoclosure ()->Bool,_ context:String,line:Int=#line) {
        assertions+=1
        if !value(){fatalError("Check failed, line \(line), \(context)")}
    }
    @MainActor static func main() throws {
        _=NSApplication.shared
        let tmp=FileManager.default.temporaryDirectory.appendingPathComponent("ClipShelfTests-"+UUID().uuidString)
        let disk=HistoryDisk(tmp)
        defer {try? disk.erase()}
        let name="local.clipshelf.checks."+UUID().uuidString
        let prefs=UserDefaults(suiteName:name)!
        defer {prefs.removePersistentDomain(forName:name)}
        let board=TempBoard()
        let m=ShelfModel(board:board,defaults:prefs,disk:disk)
        m.sync()
        test(m.shelf.current==nil,"empty")
        test(m.shelf.keep==30 && m.slots==2 && m.onTop && !m.remember,"defaults")
        // No global keys are registered by the headless tests.
        var choices: [ShelfShortcut] = []
        m.connectShortcut { choice in
            choices.append(choice)
            return choice != .controlOptionS
        }
        test(choices == [.controlOptionV] && m.shortcut == .controlOptionV,"default shortcut")
        test(m.shortcut.label == "⌃⌥V","shortcut display")
        test(ShelfShortcut.off.binding == nil,"off has no keyboard binding")
        let codes=ShelfShortcut.allCases.compactMap { $0.binding.map { (UInt64($0.modifiers)<<32) | UInt64($0.code) } }
        test(codes.count==4 && Set(codes).count==4,"unique combinations")
        test(!m.chooseShortcut(.controlOptionS) && m.shortcutWarning != nil,"notice on shortcut conflict")
        test(m.shortcut == .controlOptionV && prefs.string(forKey:"showShelfShortcut") == m.shortcut.rawValue,"prior shortcut kept")
        test(m.chooseShortcut(.controlShiftV) && m.shortcutWarning==nil,"change shortcut")
        let reopened = ShelfModel(board:board,defaults:prefs,disk:disk)
        reopened.connectShortcut { _ in true }
        test(reopened.shortcut == .controlShiftV,"shortcut survives relaunch")
        test(m.chooseShortcut(.off) && choices.last == .off,"unregister")
        reopened.connectShortcut { _ in true }
        test(reopened.shortcut == .off,"off survives relaunch")
        test(board.count==0 && m.onTop,"shortcut preferences leave clipboard and on-top unchanged")
        let a=Fixtures.exampleText,b=Fixtures.photo,c=Fixtures.files
        board.write(a);m.sync()
        test(m.shelf.current?.id==a.id,"external copy")
        test(board.count==1,"copy is never rewritten")
        board.write(b);m.sync()
        board.write(c);m.sync()
        test(m.shelf.current?.files.count==2,"file group")
        test(m.visible.map(\.id)==[b.id,a.id],"newest first")
        m.pasteFrame=CGRect(x:12,y:40,width:370,height:122)
        m.dragging=CGPoint(x:20,y:222)
        m.endDrag(a,at:m.dragging!)
        test(m.dragging==nil && m.shelf.current?.id==c.id,"drop outside well does nothing")
        m.endDrag(b,at:CGPoint(x:90,y:110))
        test(m.shelf.current?.id==b.id,"image dragged to paste box")
        m.activate(a);m.sync()
        test(m.shelf.items.map(\.id)==[c.id,b.id,a.id],"no self-duplication")
        test(m.shelf.current?.id==a.id,"paste box")
        guard case let .item(actual)=board.read() else {fatalError("missing clipboard")}
        test(actual.text==a.text,"selection writes to pasteboard")
        board.write(Clip.note(a.text));m.sync()
        test(m.shelf.items.count==3 && m.shelf.items.first?.id==a.id,"deduplicate and promote")
        let after=board.count
        m.saveNote("שלום, gradient ∇x",original:a,use:false)
        test(m.shelf.current?.text=="שלום, gradient ∇x" && board.count==after+1,"active edits propagate")
        let note=m.shelf.current!
        board.write(b);m.sync()
        let before=board.count
        m.saveNote("Preserve newer clipboard",original:note,use:false)
        test(m.shelf.current?.id==b.id && board.count==before,"editing historical note leaves active copy alone")
        test(m.shelf.items.first(where:{$0.id==note.id})?.text=="Preserve newer clipboard","note saved")
        m.saveNote("Chosen text",original:note,use:true)
        test(m.shelf.current?.text=="Chosen text","save and use")
        m.slots=1
        test(m.pageCount==2 && m.visible.count==1,"one-up")
        m.flip(100);test(m.position==1,"bound page")
        m.slots=4
        test(m.position==0 && m.pageCount==1,"reset paging after layout change")
        m.keep(2)
        test(m.shelf.items.count==2 && m.shelf.current?.id==a.id,"select survives trim")
        board.privacy();m.sync()
        test(m.shelf.activeID==nil && m.shelf.items.count==2,"private copy ignored")
        m.togglePause();board.write(c);m.sync();m.togglePause();m.sync()
        test(m.shelf.current==nil && !m.shelf.items.contains(where:{$0.id==c.id}),"paused clipboard never imported on resume")
        board.write(c);m.sync();m.sync()
        test(m.shelf.current?.id==c.id && m.shelf.items.count==2,"resume")
        board.write(b);board.afterRead={board.write(a)};m.sync()
        test(m.shelf.current?.id==c.id,"discard torn read")
        m.sync()
        test(m.shelf.current?.id==a.id,"next tick gets latest")
        test(!FileManager.default.fileExists(atPath:tmp.path),"no disk history by default")
        m.setRemember(true);disk.flush()
        test(disk.load().map(\.id)==m.shelf.items.map(\.id),"disk round-trip")
        m.remove(c);disk.flush()
        test(disk.load().count==1,"remove saved item")
        m.keep(10)
        board.write(b);m.sync();m.saveNote("Line 1\nשורה שנייה",original:nil,use:true)
        disk.flush()
        test(disk.load().first?.text=="Line 1\nשורה שנייה","preserve newlines and RTL")
        test(disk.load().first(where:{$0.id==b.id})?.items==b.items,"persist original image bytes")
        m.setRemember(false)
        test(!FileManager.default.fileExists(atPath:tmp.path),"erase on disabling disk history")
        let stale=m.shelf.activeID
        board.write(a)
        m.clear(representedBy:stale)
        guard case let .item(winner)=board.read() else {fatalError("cleared newer clipboard")}
        test(winner.id==a.id,"new clipboard after clear dialog is preserved")
        test(m.shelf.items.isEmpty,"clear all")
        m.activate(a);m.clear(representedBy:a.id);m.sync()
        test(m.shelf.current==nil && m.shelf.items.isEmpty,"clear managed clipboard")
        test(MacBoard.isSensitive(["org.nspasteboard.TransientType"]),"transient")
        test(MacBoard.isSensitive(["org.nspasteboard.ConcealedType"]),"concealed")
        test(!MacBoard.isSensitive(["public.utf8-plain-text"]),"ordinary")
        let link=Payload(flavors:["public.utf8-plain-text":Data("https://example.org/one".utf8)])
        test(Clip.from([link])?.kind == .link,"URL")
        let pdf=Payload(flavors:["com.adobe.pdf":Data([1,2,3])])
        test(Clip.from([pdf])?.kind == .pdf,"PDF")
        let rich=Payload(flavors:["public.utf8-plain-text":Data("Test".utf8),"public.rtf":Data("rtf".utf8)])
        test(Clip.from([rich])?.items.first?[.rtf]==Data("rtf".utf8),"retain rich text")
        let cg=Bitmap.from(b)!
        test(cg.width==720 && cg.height==372,"full size image")
        let src=CGSize(width:720,height:372)
        let view=Bitmap.aspect(size:src,in:CGRect(x:0,y:0,width:360,height:300))
        let cut=Bitmap.pixelRect(CGRect(x:169,y:141,width:-120,height:-63),in:view,source:src)
        test(cut==CGRect(x:98,y:42,width:240,height:126),"reverse Retina crop in letterbox")
        test(Bitmap.pixelRect(CGRect(x:1,y:2,width:10,height:6),in:view,source:src).isEmpty,"exclude padding")
        test(Bitmap.pixelRect(CGRect(x:-100,y:-100,width:800,height:800),in:view,source:src)==CGRect(origin:.zero,size:src),"clamp edges")
        var selection=CropSelection()
        let lower=CGPoint(x:169,y:141)
        let upper=CGPoint(x:49,y:78)
        selection.move(from:lower,to:upper,ended:false,in:view,source:src)
        test(selection.selected==cut,"reverse drag updates live")
        selection.move(from:lower,to:upper,ended:true,in:view,source:src)
        test(selection.selected==cut && selection.firstCorner==nil,"reverse drag complete")
        selection.move(from:upper,to:upper,ended:true,in:view,source:src)
        let full=CGRect(origin:.zero,size:src)
        test(selection.selected.isEmpty && selection.marker(in:full,source:src)==cut.origin,"click records the image location")
        let opposite=CGPoint(x:338,y:168)
        selection.move(from:opposite,to:opposite,ended:true,in:full,source:src)
        test(selection.firstCorner==nil && selection.selected==cut,"two click crop across resize")
        test(PixelFields.validate("98","42","240","126",in:src)==cut,"numeric crop agrees with gestures")
        test(PixelFields.validate("0","-1","240","126",in:src)==nil,"negative offset")
        test(PixelFields.validate("1","0","720","372",in:src)==nil,"oversized crop")
        test(PixelFields.validate("719","371","1","1",in:src)==CGRect(x:719,y:371,width:1,height:1),"last pixel")
        let cropped=Clip.image(Bitmap.png(cg.cropping(to:cut)!)!)
        test(Bitmap.from(cropped)?.width==240 && Bitmap.from(cropped)?.height==126,"lossless PNG crop round-trip")
        test(ShelfGrid.columns(4,size:CGSize(width:280,height:660))==1,"tall")
        test(ShelfGrid.columns(4,size:CGSize(width:800,height:165))==4,"wide")
        test(ShelfGrid.columns(4,size:CGSize(width:380,height:260))==2,"normal")
        test(ShelfGrid.columns(2,size:CGSize(width:320,height:415))==1,"2 cards stacked")
        test(ShelfGrid.columns(1,size:CGSize(width:320,height:415))==1,"1 card")
        let pb=NSPasteboard.withUniqueName()
        defer {pb.releaseGlobally()}
        let native=Fixtures.testPrivatePasteboard(pb)
        print("Passed \(assertions) checks")
        print("Named Mac pasteboard • \(native)")
        if native != "No pasteboard service" {test(native=="Pasteboard tests passed",native)}
    }
}
