import AppKit
import ScreenCaptureKit
import CoreImage
import AVFoundation

// Every screen gets its own flipped selection surface. Both the surface and
// ScreenCaptureKit use a top-left origin in local display points.
final class SelectionPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    var abort:(()->Void)?
    override func keyDown(with event:NSEvent) {
        if event.keyCode==53 {abort?()} else {super.keyDown(with:event)}
    }
    override func cancelOperation(_ sender:Any?) {abort?()}
}
final class SelectionView:NSView {
    var anchor:CGPoint?
    var endPoint:CGPoint?
    let completion:(CGRect?)->Void
    let live:Bool
    init(frame:NSRect,live:Bool,completion:@escaping (CGRect?)->Void) {
        self.live=live; self.completion=completion;super.init(frame:frame)
    }
    required init?(coder:NSCoder) {fatalError()}
    override var isFlipped:Bool {true}
    override func acceptsFirstMouse(for event:NSEvent?) -> Bool {true}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.crosshair)}
    var selected:CGRect? {
        guard let a=anchor,let b=endPoint else {return nil}
        return CGRect(x:a.x,y:a.y,width:b.x-a.x,height:b.y-a.y).standardized.intersection(bounds).integral
    }
    override func mouseDown(with event:NSEvent) {
        anchor=convert(event.locationInWindow,from:nil)
        endPoint=anchor;needsDisplay=true
    }
    override func mouseDragged(with event:NSEvent) {
        endPoint=convert(event.locationInWindow,from:nil);needsDisplay=true
    }
    override func mouseUp(with event:NSEvent) {
        mouseDragged(with:event)
        if let r=selected, r.width>=4 && r.height>=4 {completion(r)} else {completion(nil)}
    }
    override func rightMouseDown(with event:NSEvent){completion(nil)}
    override func draw(_ dirtyRect:NSRect) {
        NSColor.clear.setFill();bounds.fill(using:.copy)
        let shade=NSBezierPath(rect:bounds)
        if let r=selected {shade.appendRect(r)}
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.34).setFill()
        shade.fill()
        if let r=selected {
            NSColor.white.setStroke()
            NSBezierPath(rect:r).stroke()
        }
        let text:String
        if let r=selected { text="\(Int(r.width)) × \(Int(r.height)) pt" }
        else {text=(live ? "Drag to pin a live area" : "Drag to copy a screen area")+"    ·    Esc to cancel"}
        let attrs:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:14,weight:.medium),.foregroundColor:NSColor.white]
        let size=(text as NSString).size(withAttributes:attrs)
        let badge=NSRect(x:bounds.midX-size.width/2-13,y:51,width:size.width+26,height:size.height+16)
        NSColor.black.withAlphaComponent(0.77).setFill()
        NSBezierPath(roundedRect:badge,xRadius:11,yRadius:11).fill()
        (text as NSString).draw(at:NSPoint(x:badge.minX+13,y:badge.minY+8),withAttributes:attrs)
    }
}

final class AreaPicker {
    private var overlays=[SelectionPanel]()
    func stop(){
        for panel in overlays {panel.orderOut(nil);panel.close()}
        overlays.removeAll()
    }
    func start(live:Bool,completion:@escaping(NSScreen?,CGRect?)->Void) {
        stop()
        let finish:(NSScreen?,CGRect?)->Void = { [weak self] screen, rect in
            guard let self=self,!self.overlays.isEmpty else {return}
            self.stop()
            completion(screen,rect)
        }
        NSApp.activate(ignoringOtherApps:true)
        for screen in NSScreen.screens {
            let panel=SelectionPanel(contentRect:screen.frame,styleMask:[.borderless],backing:.buffered,defer:false)
            panel.isReleasedWhenClosed=false
            panel.hidesOnDeactivate=false
            panel.backgroundColor = .clear;panel.isOpaque=false;panel.hasShadow=false
            panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
            panel.level = .screenSaver
            panel.abort={finish(nil,nil)}
            panel.animationBehavior = .none
            panel.contentView=SelectionView(frame:NSRect(origin:.zero,size:screen.frame.size),live:live){finish(screen,$0)}
            panel.setFrame(screen.frame,display:false)
            overlays.append(panel)
            panel.orderFrontRegardless()
        }
        overlays.first?.makeKey()
        if overlays.isEmpty {completion(nil,nil)}
    }
}

final class LiveSource:NSObject,SCStreamOutput,SCStreamDelegate {
    private var stream:SCStream?
    private let ci=CIContext(options:[.cacheIntermediates:false])
    private let queue=DispatchQueue(label:"local.clipshelf.liveframes",qos:.userInitiated)
    var receive:((CGImage)->Void)?
    var failed:((String)->Void)?
    init(filter:SCContentFilter,config:SCStreamConfiguration) throws {
        super.init()
        let input=SCStream(filter:filter,configuration:config,delegate:self)
        try input.addStreamOutput(self,type:.screen,sampleHandlerQueue:queue)
        stream=input
    }
    func start() {
        stream?.startCapture { [weak self] error in
            if let error=error { DispatchQueue.main.async {self?.failed?(error.localizedDescription)} }
        }
    }
    func stop() {
        receive=nil;failed=nil
        let input=stream
        stream=nil
        input?.stopCapture(completionHandler:{_ in})
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) {
        DispatchQueue.main.async {[weak self] in self?.failed?(error.localizedDescription)}
    }
    func stream(_ stream:SCStream,didOutputSampleBuffer sampleBuffer:CMSampleBuffer,of type:SCStreamOutputType){
        guard type == .screen, sampleBuffer.isValid,
              let attachments=CMSampleBufferGetSampleAttachmentsArray(sampleBuffer,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let status=attachments.first?[.status] as? Int,status==SCFrameStatus.complete.rawValue,
              let pixel=sampleBuffer.imageBuffer else {return}
        let img=CIImage(cvPixelBuffer:pixel)
        guard let cg=ci.createCGImage(img,from:img.extent) else {return}
        DispatchQueue.main.async{[weak self] in self?.receive?(cg)}
    }
}

enum CaptureError:LocalizedError {
    case noScreen
    var errorDescription:String?{"The selected display is no longer available."}
}
@MainActor
enum ScreenSource {
    static func configuration(screen:NSScreen,rect:CGRect) async throws -> (SCContentFilter, SCStreamConfiguration) {
        let list=try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:false)
        guard let id=screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let display=list.displays.first(where:{$0.displayID==id.uint32Value}) else {throw CaptureError.noScreen}
        let own=list.applications.filter{$0.processID==ProcessInfo.processInfo.processIdentifier}
        let filter=SCContentFilter(display:display,excludingApplications:own,exceptingWindows:[])
        let config=SCStreamConfiguration()
        config.sourceRect=rect
        config.width=max(1,Int((rect.width*screen.backingScaleFactor).rounded()))
        config.height=max(1,Int((rect.height*screen.backingScaleFactor).rounded()))
        config.showsCursor=false
        config.capturesAudio=false
        config.minimumFrameInterval=CMTime(value:1,timescale:8)
        config.queueDepth=3
        config.pixelFormat=kCVPixelFormatType_32BGRA
        return (filter,config)
    }
}
