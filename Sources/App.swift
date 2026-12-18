import AppKit
import SwiftUI
import ScreenCaptureKit

// Non-activating panels let a user pick a copy with the original insertion
// point still in the destination app. Actual text editing uses a normal window.
final class UtilityPanel:NSPanel {
    override var canBecomeKey:Bool {true}
    override var canBecomeMain:Bool {false}
    var turnPage:((Int)->Void)?
    private var lastChange:TimeInterval=0
    override func scrollWheel(with event:NSEvent) {
        if let turn=turnPage {
            if !event.momentumPhase.isEmpty {return}
            let delta=abs(event.scrollingDeltaX)>abs(event.scrollingDeltaY) ? event.scrollingDeltaX:event.scrollingDeltaY
            if abs(delta)>=0.5 && event.timestamp-lastChange>0.27 {
                turn(delta<0 ? 1 : -1);lastChange=event.timestamp
            }
        } else {super.scrollWheel(with:event)}
    }
}

final class FirstClickView<Content:View>:NSHostingView<Content> {
    override func acceptsFirstMouse(for event:NSEvent?)->Bool { true }
}

@MainActor
final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate,NSMenuDelegate {
    #if CLIPSHELF_QA
    private let model=QASession.model()
    #else
    private let model=ShelfModel()
    #endif
    private var shelfPanel:UtilityPanel!
    private var tray:NSStatusItem!
    private let showKey = ShelfHotKey()
    private var showMenuItem: NSMenuItem!
    private var localShow: NSMenuItem!
    private let picker=AreaPicker()
    private let imspect=ImspectBridge()
    private var children:[ObjectIdentifier:NSWindow]=[:]
    private var pins:[ObjectIdentifier:PinState]=[:]
    private var counter=0
    private var captureToken=UUID()

    func applicationDidFinishLaunching(_ notification:Notification) {
        model.handle={ [weak self] in self?.handle($0) }
        model.edited={ [weak self] clip in
            guard let self=self else {return}
            for pin in self.pins.values where pin.clip?.id==clip.id {pin.clip=clip}
        }
        model.itemsChanged={ [weak self] in self?.refreshIcon() }
        imspect.onFailure={ [weak self] reason in self?.warn("Imspect",reason) }
        installMenus()
        let p=makePanel("ClipShelf",size:NSSize(width:396,height:508))
        #if CLIPSHELF_QA
        p.title=QASession.result
        #endif
        p.contentMinSize=NSSize(width:265,height:260)
        p.turnPage={ [weak self] n in self?.model.flip(n) }
        p.contentView=hosting(ShelfView(model:model),in:p)
        p.center()
        p.setFrameAutosaveName("ClipShelf.Main.1")
        shelfPanel=p
        setLevel()
        showKey.onPress = { [weak self] in self?.bringShelfForward() }
        model.connectShortcut { [weak self] choice in
            guard let self = self, self.showKey.set(choice) else { return false }
            choice.display(on: self.showMenuItem)
            self.showMenuItem.isHidden = choice == .off
            self.localShow.isHidden = choice != .off
            return true
        }
        #if CLIPSHELF_QA
        QASession.checkShortcut(showKey, panel: p)
        #endif
        model.start()
        showShelf()
    }
    func applicationWillTerminate(_ notification:Notification) {
        showKey.stop()
        picker.stop()
        for pin in pins.values {pin.finish()}
        model.stop()
        #if CLIPSHELF_QA
        QASession.pb.releaseGlobally()
        #endif
        imspect.clean()
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {showShelf();return true}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}

    private func makePanel(_ title:String,size:NSSize)->UtilityPanel {
        let p=UtilityPanel(contentRect:NSRect(origin:.zero,size:size),
            styleMask:[.nonactivatingPanel,.titled,.closable,.miniaturizable,.resizable],
            backing:.buffered,defer:false)
        p.title=title
        p.hidesOnDeactivate=false
        p.becomesKeyOnlyIfNeeded=true
        p.isReleasedWhenClosed=false
        p.isMovableByWindowBackground=false
        p.level = .floating
        p.titlebarSeparatorStyle = .none
        p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary]
        p.delegate=self
        return p
    }
    private func hosting<V:View>(_ content:V,in window:NSWindow)->NSHostingView<V> {
        let host=FirstClickView(rootView:content)
        host.sizingOptions=[]
        host.frame=window.contentView?.bounds ?? .zero
        host.autoresizingMask=[.width,.height]
        return host
    }
    private func setLevel() {
        guard let p=shelfPanel else {return}
        p.level=model.onTop ? .floating:.normal
        p.collectionBehavior=model.onTop ? [.canJoinAllSpaces,.fullScreenAuxiliary]:[.moveToActiveSpace,.fullScreenAuxiliary]
    }
    @objc private func bringShelfForward() {
        showShelf()
        #if CLIPSHELF_QA
        shelfPanel.title = "Shortcut received · " + showKey.current.label
        #endif
    }
    @objc func showShelf(){
        guard let p=shelfPanel else {return}
        // Leave keyboard focus in the destination app even when recovering
        // from Hide or a minimized panel. The user's On top setting stays put.
        if NSApp.isHidden {NSApp.unhideWithoutActivation()}
        if p.isMiniaturized {p.deminiaturize(nil)}
        if !p.isOnActiveSpace && !model.onTop {p.orderOut(nil)}
        p.orderFrontRegardless()
    }
    @objc private func toggleShelf(){
        if shelfPanel.isVisible && !shelfPanel.isMiniaturized {shelfPanel.orderOut(nil)}
        else {showShelf()}
    }
    @objc private func toggleTop(){model.onTop.toggle();showShelf()}
    @objc private func pause(){model.togglePause()}
    @objc private func copyArea(){capture(live:false)}
    @objc private func pinArea(){capture(live:true)}
    @objc private func newNote(){edit(nil)}
    @objc private func unlock(){ for pin in pins.values where pin.locked {pin.setClickThrough(false)} }
    @objc private func closePins(){
        for p in Array(pins.values) {p.window?.close()}
    }
    @objc private func quit(){NSApp.terminate(nil)}

    private func handle(_ action:ShelfAction) {
        switch action {
        case .clear: clear()
        case .toggleTop: setLevel()
        case .show: showShelf()
        case .pin(let item):openPin(clip:item)
        case .inspect(let item):imspect.open(item)
        case .crop(let item):crop(item)
        case .capture(let live):capture(live:live)
        case .edit(let item):edit(item)
        }
    }

    @objc private func clear() {
        model.sync()
        let id=model.shelf.activeID
        let alert=NSAlert()
        alert.messageText="Clear ClipShelf?"
        alert.informativeText="This removes all copies and notes and closes all pins and editors. Original files stay intact." +
            (id == nil ? "":" The Mac clipboard will also be emptied if it still contains the displayed copy.")
        alert.addButton(withTitle:"Clear all").hasDestructiveAction=true
        alert.addButton(withTitle:"Cancel").keyEquivalent="\u{1b}"
        showShelf()
        alert.beginSheetModal(for:shelfPanel) { [weak self] response in
            guard let self=self, response == .alertFirstButtonReturn else {return}
            self.captureToken=UUID()
            self.picker.stop()
            for window in Array(self.children.values) {window.close()}
            self.model.clear(representedBy:id)
            self.imspect.clean()
        }
    }
    private func warn(_ title:String,_ reason:String) {
        let a=NSAlert()
        a.messageText=title;a.informativeText=reason
        a.addButton(withTitle:"OK")
        showShelf()
        if shelfPanel.attachedSheet==nil {a.beginSheetModal(for:shelfPanel)}
        else {model.message(reason)}
    }

    private func detail(_ title:String,size:CGSize,minimum:CGSize) -> NSWindow {
        let w=NSWindow(contentRect:CGRect(origin:.zero,size:size),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        w.title=title
        w.isReleasedWhenClosed=false
        w.contentMinSize=minimum
        w.level = .floating
        w.collectionBehavior=[.moveToActiveSpace,.fullScreenAuxiliary]
        w.delegate=self
        // An always-on-top shelf may be on a different display from the
        // most recent key window. Keep its editor visible on the same display.
        if let area=shelfPanel.screen?.visibleFrame {
            let panel=shelfPanel.frame
            let right=panel.maxX+12
            let left=panel.minX-12-w.frame.width
            var x=area.midX-w.frame.width/2
            if right+w.frame.width<=area.maxX {x=right}
            else if left>=area.minX {x=left}
            let y=min(panel.maxY,area.maxY)
            w.setFrameTopLeftPoint(NSPoint(x:max(area.minX,x),y:max(y,min(area.maxY,area.minY+w.frame.height))))
        } else { w.center() }
        children[ObjectIdentifier(w)]=w
        return w
    }
    private func edit(_ item:Clip?) {
        let w=detail(item==nil ? "New note":"Edit text",size:CGSize(width:430,height:264),minimum:CGSize(width:350,height:135))
        let view=NoteEditor(original:item,save:{ [weak self,weak w] text,use in
            self?.model.saveNote(text,original:item,use:use)
            w?.close()
            self?.showShelf()
        },close:{[weak w] in w?.close()})
        w.contentView=hosting(view,in:w)
        NSApp.activate(ignoringOtherApps:true)
        w.makeKeyAndOrderFront(nil)
    }
    private func crop(_ item:Clip) {
        guard let image=Bitmap.from(item) else {warn("Image unavailable","The original image could not be read at full resolution.");return}
        let screen=(shelfPanel.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width:1200,height:820)
        let w=detail("Crop image",size:CGSize(width:min(screen.width*0.77,825),height:min(screen.height*0.76,610)),minimum:CGSize(width:440,height:260))
        let view=CropEditor(image:image,finish:{ [weak self,weak w] clip,inspect in
            w?.close()
            if inspect {self?.imspect.open(clip)}
            else {self?.model.activate(clip,isNew:true);self?.showShelf()}
        },close:{[weak w] in w?.close()})
        w.contentView=hosting(view,in:w)
        NSApp.activate(ignoringOtherApps:true);w.makeKeyAndOrderFront(nil)
    }

    private func openPin(clip:Clip?=nil,feed:LiveSource?=nil,size:CGSize?=nil) {
        var size=size ?? CGSize(width:323,height:193)
        if let clip=clip,clip.isPhoto,let img=Thumbnails.shared.get(clip) {
            size=Bitmap.aspect(size:img.size,in:CGRect(x:0,y:0,width:464,height:365)).size
        }
        size=CGSize(width:max(234,min(720,size.width+10)),height:max(106,min(540,size.height+44)))
        let p=makePanel(feed == nil ? "Pinned "+(clip?.label.lowercased() ?? "item"):"Live screen area",size:size)
        let key=ObjectIdentifier(p)
        let state=PinState(clip)
        state.window=p
        state.changed={ [weak self] in self?.refreshIcon() }
        state.feed=feed
        pins[key]=state;children[key]=p
        p.contentMinSize=CGSize(width:222,height:93)
        p.contentView=hosting(PinView(pin:state,model:model),in:p)
        let vis=shelfPanel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1400,height:920)
        let base=shelfPanel.frame
        let x=base.maxX+size.width+17 < vis.maxX ? base.maxX+12 : base.minX-size.width-12
        let offset=CGFloat(counter%6)*18
        counter+=1
        p.setFrameTopLeftPoint(NSPoint(x:max(vis.minX,min(x+offset,vis.maxX-p.frame.width)),
            y:min(vis.maxY,max(vis.minY+p.frame.height,base.maxY-offset))))
        p.orderFrontRegardless()
        feed?.receive={ [weak state] frame in state?.frame=frame }
        feed?.failed={ [weak self,weak state] reason in
            state?.window?.close()
            self?.warn("Live view ended",reason)
        }
        feed?.start()
        refreshIcon()
    }
    func windowWillClose(_ notification:Notification) {
        guard let w=notification.object as? NSWindow else {return}
        let id=ObjectIdentifier(w)
        pins.removeValue(forKey:id)?.finish()
        children.removeValue(forKey:id)
        refreshIcon()
    }
    func windowShouldClose(_ sender:NSWindow) -> Bool {
        if sender===shelfPanel {sender.orderOut(nil);return false}
        return true
    }
    private func capture(live:Bool) {
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            warn("Screen recording access needed","Enable ClipShelf in System Settings → Privacy & Security → Screen & System Audio Recording, then reopen it. Clipboard history and image editing work without this permission.")
            return
        }
        let token=UUID()
        captureToken=token
        let wasVisible=shelfPanel.isVisible
        shelfPanel.orderOut(nil)
        picker.start(live:live) { [weak self] screen,rect in
            guard let self=self else {return}
            if wasVisible {self.showShelf()}
            guard let screen=screen,let rect=rect else {return}
            Task { @MainActor [weak self] in
                guard let self=self else {return}
                do {
                    let (filter,config)=try await ScreenSource.configuration(screen:screen,rect:rect)
                    guard token==self.captureToken else {return}
                    if live {
                        let source=try LiveSource(filter:filter,config:config)
                        self.openPin(feed:source,size:rect.size)
                    } else {
                        let image=try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
                        guard token==self.captureToken,let data=Bitmap.png(image) else {return}
                        self.model.activate(Clip.image(data),isNew:true)
                        self.showShelf()
                    }
                } catch {self.warn("Couldn’t capture this area",error.localizedDescription)}
            }
        }
    }

    @discardableResult private func add(_ menu:NSMenu,_ title:String,_ action:Selector,key:String="",target:AnyObject?=nil)->NSMenuItem {
        let entry=NSMenuItem(title:title,action:action,keyEquivalent:key)
        entry.target=target ?? self
        menu.addItem(entry)
        return entry
    }
    private func installMenus(){
        let main=NSMenu()
        func sub(_ name:String)->NSMenu {
            let e=NSMenuItem();main.addItem(e)
            let menu=NSMenu(title:name);e.submenu=menu;return menu
        }
        let mac=sub("ClipShelf")
        add(mac,"About ClipShelf",#selector(NSApplication.orderFrontStandardAboutPanel(_:)),target:NSApp)
        mac.addItem(.separator())
        add(mac,"Hide ClipShelf",#selector(NSApplication.hide(_:)),key:"h",target:NSApp)
        add(mac,"Quit ClipShelf",#selector(quit),key:"q")
        let file=sub("File")
        add(file,"New note…",#selector(newNote),key:"n")
        add(file,"Copy screen area…",#selector(copyArea),key:"k")
        add(file,"Pin live screen area…",#selector(pinArea),key:"l")
        file.addItem(.separator())
        add(file,"Clear all…",#selector(clear))
        file.addItem(withTitle:"Close",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=sub("Edit")
        edit.addItem(withTitle:"Undo",action:Selector(("undo:")),keyEquivalent:"z")
        edit.addItem(withTitle:"Redo",action:Selector(("redo:")),keyEquivalent:"Z")
        edit.addItem(.separator())
        edit.addItem(withTitle:"Cut",action:#selector(NSText.cut(_:)),keyEquivalent:"x")
        edit.addItem(withTitle:"Copy",action:#selector(NSText.copy(_:)),keyEquivalent:"c")
        edit.addItem(withTitle:"Paste",action:#selector(NSText.paste(_:)),keyEquivalent:"v")
        edit.addItem(withTitle:"Select All",action:#selector(NSText.selectAll(_:)),keyEquivalent:"a")
        let window=sub("Window")
        showMenuItem = add(window,"Bring shelf to front",#selector(bringShelfForward))
        showMenuItem.isHidden = true
        localShow = add(window,"Show shelf",#selector(showShelf),key:"1")
        localShow.allowsKeyEquivalentWhenHidden = true
        add(window,"Unlock all pins",#selector(unlock),key:"u")
        add(window,"Close all pins",#selector(closePins))
        NSApp.mainMenu=main
        NSApp.windowsMenu=window
        tray=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        let menu=NSMenu()
        menu.delegate=self;tray.menu=menu
        refreshIcon()
    }
    private func refreshIcon() {
        guard let button=tray?.button else {return}
        let locked=pins.values.contains(where:{$0.locked})
        let icon=locked ? "lock.open":"square.stack.3d.up"
        button.image=NSImage(systemSymbolName:icon,accessibilityDescription:"ClipShelf")
        button.image?.isTemplate=true
        button.title=model.paused ? " Ⅱ":""
        button.toolTip=locked ? "ClipShelf · Unlock pins":"ClipShelf"
    }
    func menuNeedsUpdate(_ menu:NSMenu) {
        menu.removeAllItems()
        let visible = shelfPanel.isVisible && !shelfPanel.isMiniaturized && !NSApp.isHidden
        let show = add(menu,visible ? "Bring shelf to front" : "Show shelf",#selector(bringShelfForward))
        model.shortcut.display(on: show)
        if visible {add(menu,"Hide shelf",#selector(toggleShelf))}
        add(menu,"Always on top",#selector(toggleTop)).state=model.onTop ? .on:.off
        add(menu,model.paused ? "Resume clipboard capture":"Pause clipboard capture",#selector(pause))
        menu.addItem(.separator())
        add(menu,"New note…",#selector(newNote))
        add(menu,"Copy screen area…",#selector(copyArea))
        add(menu,"Pin live screen area…",#selector(pinArea))
        if !pins.isEmpty {
            if pins.values.contains(where:{$0.locked}) {add(menu,"Unlock all pins",#selector(unlock))}
            add(menu,"Close all pins",#selector(closePins))
        }
        menu.addItem(.separator())
        add(menu,"Clear all…",#selector(clear))
        add(menu,"Quit ClipShelf",#selector(quit),key:"q")
    }
}

@main
struct Launch {
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate=AppDelegate()
        app.delegate=delegate
        withExtendedLifetime(delegate){app.run()}
    }
}
