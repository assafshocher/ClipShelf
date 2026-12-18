import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ClipKind: String, Codable {
    case text, link, image, files, pdf
    var label: String {
        switch self {
        case .text: return "Text"
        case .link: return "Link"
        case .image: return "Image"
        case .files: return "Files"
        case .pdf: return "PDF"
        }
    }
    var icon: String {
        switch self {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .files: return "doc.on.doc"
        case .pdf: return "doc.richtext"
        }
    }
}

// Store the public representations, including the original rich text. The app
// never has to replace the user's pasteboard just to observe a copy.
struct Payload: Codable, Equatable {
    var flavors: [String: Data]
    subscript(_ type: NSPasteboard.PasteboardType) -> Data? { flavors[type.rawValue] }
    func text(_ type: NSPasteboard.PasteboardType) -> String? {
        self[type].flatMap { String(data: $0, encoding: .utf8) }
    }
    var cost: Int { flavors.values.reduce(0) { $0 + $1.count } }
    var url: URL? { text(.fileURL).flatMap { URL(string:$0) }.flatMap { $0.isFileURL ? $0 : nil } }
    var string: String? { text(.string) ?? text(.URL) }
    static let imageTypes: [NSPasteboard.PasteboardType] =
        [.png, .init("public.jpeg"), .init("public.heic"), .init("org.webmproject.webp"),
         .init("com.compuserve.gif"), .tiff, .init("public.bmp")]
    var raster: Data? { Self.imageTypes.lazy.compactMap { self[$0] }.first }
}

struct Clip: Codable, Identifiable {
    var id = UUID()
    var revision = UUID()
    var kind: ClipKind
    var items: [Payload]
    var isNote = false
    var cost: Int { items.reduce(0) { $0 + $1.cost } }
    var text: String { items.first?.string ?? "" }
    var files: [URL] { items.compactMap(\.url) }
    var editable: Bool { kind == .text || kind == .link }
    var photoFile: URL? {
        guard kind == .files, items.count == 1, let url = files.first,
              UTType(filenameExtension:url.pathExtension)?.conforms(to:.image) == true else { return nil }
        return url
    }
    var isPhoto: Bool { kind == .image || photoFile != nil }
    var label: String {
        if isNote { return "Note" }
        if kind == .files { return files.count == 1 ? "File" : "\(files.count) files" }
        return kind.label
    }
    static func note(_ text: String, id: UUID = UUID()) -> Clip {
        let p = Payload(flavors:[NSPasteboard.PasteboardType.string.rawValue:Data(text.utf8)])
        return Clip(id:id,kind:.text,items:[p],isNote:true)
    }
    static func image(_ data: Data) -> Clip {
        Clip(kind:.image,items:[Payload(flavors:[NSPasteboard.PasteboardType.png.rawValue:data])])
    }
    static func from(_ parts: [Payload]) -> Clip? {
        guard let first = parts.first else { return nil }
        let kind: ClipKind
        if parts.allSatisfy({$0.url != nil}) { kind = .files }
        else if first[.pdf] != nil && first[.png] == nil { kind = .pdf }
        else if first.raster != nil && (first.string?.isEmpty != false || first[.html] == nil) { kind = .image }
        else if let value = first.string, !value.isEmpty {
            let scheme = URL(string:value)?.scheme?.lowercased() ?? ""
            kind = (["https","http","mailto"].contains(scheme) && value.rangeOfCharacter(from:.whitespacesAndNewlines) == nil) ? .link : .text
        } else if first[.pdf] != nil { kind = .pdf }
        else if first.raster != nil { kind = .image }
        else { return nil }
        return Clip(kind:kind,items:parts)
    }
}

enum BoardValue {
    case item(Clip)
    case ignored(String)
}

protocol CopyBoard: AnyObject {
    var count: Int { get }
    func read() -> BoardValue
    func write(_ item: Clip) -> Bool
    func clear()
}

final class MacBoard: CopyBoard {
    let board: NSPasteboard
    init(_ pasteboard:NSPasteboard = .general) { board = pasteboard }
    var count:Int { board.changeCount }

    static func isSensitive(_ list: [String]) -> Bool {
        list.contains { value in
            let key = value.lowercased()
            return key.contains("concealedtype") || key.contains("transienttype") ||
                   key.contains("agilebits.onepassword") || key.contains("com.apple.password") ||
                   key == "org.nspasteboard.transient" || key == "org.nspasteboard.concealed"
        }
    }

    static let wantedTypes:[NSPasteboard.PasteboardType] = [.string,.URL,.rtf,.rtfd,.html,.pdf,
        .init("public.url-name"),.init("public.utf16-plain-text"),.init("public.utf16-external-plain-text"),
        .init("public.svg-image"),.init("com.apple.flat-rtfd")] + Payload.imageTypes

    func read() -> BoardValue {
        let types = board.types ?? []
        if Self.isSensitive(types.map(\.rawValue)) { return .ignored("Private copy skipped") }
        guard let entries = board.pasteboardItems, !entries.isEmpty else { return .ignored("Clipboard empty") }
        guard !entries.contains(where:{ Self.isSensitive($0.types.map(\.rawValue)) }) else {
            return .ignored("Private copy skipped")
        }
        // A Finder file copy represents references, not a request to read every file.
        let files = entries.allSatisfy { $0.types.contains(.fileURL) }
        var payloads:[Payload] = []
        var bytes = 0
        for item in entries {
            var values:[String:Data] = [:]
            if files {
                if let string=item.string(forType:.fileURL) {
                    values[NSPasteboard.PasteboardType.fileURL.rawValue]=Data(string.utf8)
                }
            } else {
                for type in Self.wantedTypes where item.types.contains(type) {
                    if values[type.rawValue] != nil { continue }
                    if type == .tiff && values[NSPasteboard.PasteboardType.png.rawValue] != nil { continue }
                    if let data=item.data(forType:type) {
                        bytes += data.count
                        if bytes > Shelf.maximumBytes { return .ignored("Copy too large to keep") }
                        values[type.rawValue]=data
                    }
                }
                if values[NSPasteboard.PasteboardType.string.rawValue] == nil {
                    if let str=item.string(forType:.string) ?? item.string(forType:.URL) {
                        values[NSPasteboard.PasteboardType.string.rawValue]=Data(str.utf8)
                    } else if let rtf = values[NSPasteboard.PasteboardType.rtf.rawValue],
                              let str = NSAttributedString(rtf:rtf,documentAttributes:nil)?.string {
                        values[NSPasteboard.PasteboardType.string.rawValue]=Data(str.utf8)
                    }
                }
            }
            guard !values.isEmpty else { return .ignored("Unsupported clipboard type") }
            payloads.append(Payload(flavors:values))
        }
        if let clip=Clip.from(payloads) { return .item(clip) }
        return .ignored("Unsupported clipboard type")
    }

    func write(_ item:Clip) -> Bool {
        if item.kind == .files {
            let urls = item.files
            guard !urls.isEmpty && urls.count == item.items.count else {return false}
            board.clearContents()
            return board.writeObjects(urls as [NSURL])
        }
        let entries = item.items.map { part -> NSPasteboardItem in
            let out=NSPasteboardItem()
            for (name,data) in part.flavors { out.setData(data,forType:.init(name)) }
            return out
        }
        guard !entries.isEmpty else {return false}
        board.clearContents()
        return board.writeObjects(entries)
    }
    func clear() { board.clearContents() }
}

struct Shelf {
    static let maximumBytes = 256 * 1024 * 1024
    private(set) var items:[Clip]=[]
    private(set) var activeID:UUID?
    private(set) var keep:Int
    var current:Clip? { items.first { $0.id==activeID } }
    var others:[Clip] { items.filter { $0.id != activeID } }
    init(keep:Int, restored:[Clip]=[]) {
        self.keep=min(200,max(1,keep))
        items=restored
        trim()
    }
    // Selecting a historical item changes the paste target, not the order of copies.
    mutating func select(_ item:Clip) {
        guard items.contains(where:{$0.id==item.id && $0.revision==item.revision}) else {
            capture(item)
            return
        }
        activeID=item.id
    }
    mutating func forgetTarget() { activeID=nil }
    mutating func capture(_ item:Clip) {
        var candidate=item
        if let duplicate=items.first(where:{$0.items == item.items && $0.kind == item.kind}) {
            candidate=duplicate
        }
        items.removeAll { $0.id == candidate.id || $0.id == item.id }
        items.insert(candidate,at:0)
        activeID=candidate.id
        trim()
    }
    mutating func update(_ item:Clip) {
        if let index = items.firstIndex(where:{$0.id==item.id}) {items[index]=item}
        else { items.insert(item,at:0) }
        trim()
    }
    mutating func remove(_ id:UUID) {
        if activeID==id { activeID=nil }
        items.removeAll {$0.id==id}
    }
    mutating func clear() {items.removeAll();activeID=nil}
    mutating func setLimit(_ n:Int) {keep=min(200,max(1,n));trim()}
    private mutating func trim() {
        var total=items.reduce(0){$0+$1.cost}
        while items.count > keep || (total > Self.maximumBytes && items.count > 1) {
            guard let index=items.lastIndex(where:{$0.id != activeID}) else {break}
            total -= items.remove(at:index).cost
        }
    }
}

// History is opt-in. One binary file per revision avoids rewriting all images
// on every copy. The index contains only UUIDs in most-recent-first order.
final class HistoryDisk {
    let folder:URL
    private let fm=FileManager.default
    private let queue=DispatchQueue(label:"local.clipshelf.archive",qos:.utility)
    private var index:URL {folder.appendingPathComponent("order.json")}
    init(_ folder:URL) {self.folder=folder}
    func load() -> [Clip] {
        queue.sync {
            guard let data=try? Data(contentsOf:index),
                  let ids=try? JSONDecoder().decode([UUID].self,from:data) else {return []}
            var clips=[Clip](), bytes=0
            for revision in ids.prefix(200) {
                let url=folder.appendingPathComponent(revision.uuidString+".clip")
                guard let data=try? Data(contentsOf:url,options:.mappedIfSafe),
                      let clip=try? PropertyListDecoder().decode(Clip.self,from:data),
                      revision == clip.revision, !clip.items.isEmpty else {continue}
                bytes+=clip.cost
                if bytes>Shelf.maximumBytes {break}
                clips.append(clip)
            }
            return clips
        }
    }
    func save(_ clips:[Clip],onError:@escaping ()->Void) {
        queue.async { [self] in
            do {
                try fm.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
                let encoder=PropertyListEncoder()
                encoder.outputFormat = .binary
                let ids = clips.map(\.revision)
                for clip in clips {
                    let file=folder.appendingPathComponent(clip.revision.uuidString+".clip")
                    if !fm.fileExists(atPath:file.path) {
                        try encoder.encode(clip).write(to:file,options:.atomic)
                    }
                }
                try JSONEncoder().encode(ids).write(to:index,options:.atomic)
                let live=Set(ids.map { $0.uuidString+".clip" })
                for url in try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
                        where url.pathExtension=="clip" && !live.contains(url.lastPathComponent) {
                    try fm.removeItem(at:url)
                }
            } catch { DispatchQueue.main.async(execute:onError) }
        }
    }
    func erase() throws {
        try queue.sync { if fm.fileExists(atPath:folder.path) {try fm.removeItem(at:folder)} }
    }
    func flush() {queue.sync {}}
}
