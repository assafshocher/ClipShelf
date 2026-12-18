import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ShelfAction {
    case edit(Clip?), pin(Clip), inspect(Clip), crop(Clip), capture(live:Bool), clear, toggleTop, show
}

final class ShelfModel:ObservableObject {
    @Published private(set) var shelf:Shelf
    @Published var page=0
    @Published var dragging:CGPoint?
    var pasteFrame=CGRect.zero
    func endDrag(_ clip:Clip,at point:CGPoint) {
        dragging=nil
        if pasteFrame.contains(point) { activate(clip) }
    }
    @Published var slots:Int {didSet{defaults.set(slots,forKey:"slots");page=0}}
    @Published var onTop:Bool {didSet{defaults.set(onTop,forKey:"onTop");handle(.toggleTop)}}
    @Published private(set) var paused=false
    @Published private(set) var remember:Bool
    @Published private(set) var shortcut: ShelfShortcut = .off
    @Published private(set) var shortcutWarning: String?
    private var registerShortcut: (ShelfShortcut) -> Bool = { _ in false }
    @Published private(set) var emptyMessage=""
    @Published var notice:String?
    var handle:(ShelfAction)->Void = {_ in}
    var itemsChanged:()->Void = {}
    var edited:(Clip)->Void = {_ in}
    private let defaults:UserDefaults
    private let board:CopyBoard
    private let disk:HistoryDisk
    private var seen:Int?
    private var timer:Timer?
    private var messageTask:DispatchWorkItem?
    var pageCount:Int {max(1,(shelf.others.count+slots-1)/slots)}
    var visible:[Clip] { Array(shelf.others.dropFirst(min(pageCount-1,page)*slots).prefix(slots)) }
    var position:Int { min(pageCount-1,page) }

    init(board:CopyBoard = MacBoard(),defaults:UserDefaults = .standard,disk:HistoryDisk?=nil) {
        self.defaults=defaults
        self.board=board
        let folder=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("ClipShelf/History",isDirectory:true)
        let storage=disk ?? HistoryDisk(folder)
        self.disk=storage
        let saved=defaults.bool(forKey:"historyOnDisk")
        remember=saved
        let setting=defaults.integer(forKey:"slots")
        slots=[1,2,4].contains(setting) ? setting : 2
        let count=defaults.integer(forKey:"keep")
        shelf=Shelf(keep:count==0 ? 30 : count,restored:saved ? storage.load() : [])
        onTop=defaults.object(forKey:"onTop") as? Bool ?? true
    }
    func connectShortcut(_ register: @escaping (ShelfShortcut) -> Bool) {
        registerShortcut = register
        let preference = defaults.string(forKey: "showShelfShortcut").flatMap(ShelfShortcut.init(rawValue:))
        let choice = preference ?? .controlOptionV
        if !chooseShortcut(choice) {
            message("\(choice.label) unavailable. Choose a shortcut in shelf settings.")
        }
    }
    @discardableResult
    func chooseShortcut(_ choice: ShelfShortcut) -> Bool {
        guard registerShortcut(choice) else {
            shortcutWarning = "\(choice.label) is unavailable. Try another combination."
            return false
        }
        shortcutWarning = nil
        shortcut = choice
        defaults.set(choice.rawValue, forKey: "showShelfShortcut")
        return true
    }
    func start() {
        timer?.invalidate()
        sync()
        let t=Timer(timeInterval:0.12,repeats:true) { [weak self] _ in
            autoreleasepool { self?.sync() }
        }
        t.tolerance=0.018
        RunLoop.main.add(t,forMode:.common)
        timer=t
    }
    func stop() {timer?.invalidate(); timer=nil; disk.flush()}
    func sync() {
        let change=board.count
        guard change != seen else {return}
        if paused {
            seen=change
            if shelf.activeID != nil {shelf.forgetTarget()}
            emptyMessage="Capture paused"
            return
        }
        let result=board.read()
        guard change==board.count else {return}
        seen=change
        switch result {
        case let .item(clip):
            shelf.capture(clip)
            page=0
            emptyMessage=""
            changed()
        case let .ignored(message):
            shelf.forgetTarget()
            emptyMessage=message
            itemsChanged()
        }
    }
    func togglePause() {
        if !paused {sync()}
        else {
            if seen != board.count { shelf.forgetTarget() }
            seen=board.count
            if shelf.activeID==nil {emptyMessage="Copy to resume filling the shelf"}
        }
        paused.toggle()
        itemsChanged()
    }
    func activate(_ item:Clip, isNew:Bool=false) {
        sync()
        if board.write(item) {
            seen=board.count
            emptyMessage=""
            if isNew {shelf.capture(item); page=0}
            else {shelf.select(item)}
            changed()
        } else {
            seen=nil;sync();message("Couldn’t write to the clipboard.")
        }
    }
    func saveNote(_ text:String, original:Clip?, use:Bool) {
        guard !text.isEmpty else {return}
        sync()
        let item=Clip.note(text,id:original?.id ?? UUID())
        // If something else was copied mid-edit, Save keeps that newer copy active.
        if use || shelf.activeID == item.id || (shelf.items.count >= shelf.keep && shelf.keep==1) {
            activate(item,isNew:original==nil)
        } else {
            shelf.update(item);page=0;changed()
        }
        edited(item)
    }
    func remove(_ item:Clip) {
        sync()
        if shelf.activeID == item.id && seen==board.count {board.clear();seen=board.count;emptyMessage="Clipboard empty"}
        shelf.remove(item.id);changed()
    }
    func clear(representedBy id:UUID?) {
        if id != nil && id==shelf.activeID && seen==board.count {
            board.clear()
        }
        seen=board.count
        shelf.clear()
        emptyMessage=""
        page=0
        Thumbnails.shared.drop()
        do {try disk.erase()} catch {message("Couldn’t erase the history on disk.")}
        itemsChanged()
    }
    func keep(_ n:Int) {
        shelf.setLimit(n)
        defaults.set(shelf.keep,forKey:"keep")
        changed()
    }
    func setRemember(_ value:Bool) {
        if !value {
            do {try disk.erase()} catch {message("Couldn’t erase the history on disk."); return}
        }
        remember=value;defaults.set(value,forKey:"historyOnDisk")
        if value {persist()}
    }
    func flip(_ delta:Int) {page=min(max(0,position+delta),pageCount-1)}
    func message(_ s:String) {
        messageTask?.cancel()
        notice=s
        let task=DispatchWorkItem{[weak self] in self?.notice=nil}
        messageTask=task
        DispatchQueue.main.asyncAfter(deadline:.now()+3.5,execute:task)
    }
    private func persist() {
        if remember {
            disk.save(shelf.items) { [weak self] in self?.message("Couldn’t save history to disk.") }
        }
    }
    private func changed() {
        if page>=pageCount {page=pageCount-1}
        persist()
        itemsChanged()
    }
}

extension UTType {
    static let clipShelfItem = UTType(exportedAs:"local.clipshelf.history-item")
}
extension Clip {
    func provider() -> NSItemProvider {
        let provider:NSItemProvider
        if kind == .files, let file=files.first, files.count==1 {
            provider=NSItemProvider(object:file as NSURL)
        } else {
            provider=NSItemProvider()
            // Offer a standard representation to other apps in addition to the internal token.
            if let first=items.first, items.count==1 {
                let types:[NSPasteboard.PasteboardType]
                switch kind {
                case .image: types=Payload.imageTypes
                case .pdf: types=[.pdf]
                case .link: types=[.URL,.string]
                case .text: types=[.rtf,.html,.string]
                case .files: types=[]
                }
                for type in types {
                    guard let value=first[type] else {continue}
                    provider.registerDataRepresentation(forTypeIdentifier:type.rawValue,visibility:.all) { cb in cb(value,nil);return nil }
                }
            }
        }
        let token=Data(id.uuidString.utf8)
        provider.registerDataRepresentation(forTypeIdentifier:UTType.clipShelfItem.identifier,visibility:.ownProcess) {cb in cb(token,nil);return nil}
        return provider
    }
}
