import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Color {
    static let sea = Color(nsColor:NSColor(name:nil,dynamicProvider:{ appearance in
        if appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua {
            return NSColor(srgbRed:0.31,green:0.83,blue:0.75,alpha:1)
        }
        return NSColor(srgbRed:0.015,green:0.43,blue:0.397,alpha:1)
    }))
    static let ink = Color(nsColor:.labelColor)
    static let muted = Color(nsColor:.secondaryLabelColor)
    static let card = Color(nsColor:.textBackgroundColor)
    static let canvas = Color(nsColor:.windowBackgroundColor)
}

struct SoftButton: ButtonStyle {
    let active:Bool
    var pad:CGFloat=5
    @State private var hovering=false
    func makeBody(configuration:Configuration) -> some View {
        configuration.label
            .font(.system(size:12,weight:.medium))
            .foregroundStyle(active ? Color.sea : (hovering ? Color.primary : Color.muted))
            .padding(pad)
            .background(RoundedRectangle(cornerRadius:6).fill(active ? Color.sea.opacity(0.12) : Color.primary.opacity(hovering ? 0.08 : 0)))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.52 : 1)
            .onHover {hovering=$0}
    }
}
struct ToolButton:View {
    let icon:String
    let name:String
    var active=false
    var caption=false
    var run:()->Void
    init(_ icon:String,_ name:String,active:Bool=false,caption:Bool=false, action:@escaping ()->Void) {
        self.icon=icon;self.name=name;self.active=active; self.caption=caption;self.run=action
    }
    var body:some View {
        Button(action:run) {
            HStack(spacing:4) {
                Image(systemName:icon).frame(minWidth:14,minHeight:14)
                if caption {Text(name).lineLimit(1)}
            }
        }.buttonStyle(SoftButton(active:active)).help(name).accessibilityLabel(name)
    }
}

struct ClipPreview:View {
    let clip:Clip
    var large=false
    var body:some View {
        GeometryReader {g in
            let compact=g.size.height < 54
            Group {
                if (clip.isPhoto || clip.kind == .pdf), let image=Thumbnails.shared.get(clip) {
                    Image(nsImage:image).resizable().interpolation(.high).scaledToFit()
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                        .accessibilityLabel(clip.files.first?.lastPathComponent ?? "Copied "+clip.label)
                } else if clip.editable {
                    let size:CGFloat=large && !compact ? 15 : 13
                    Text(verbatim:String(clip.text.prefix(5000))).font(.system(size:size))
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                        .lineLimit(max(1,Int((g.size.height+3)/(size*1.23+2))))
                        .foregroundStyle(clip.kind == .link ? Color.sea : .ink)
                        .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                } else if clip.kind == .files {
                    VStack(alignment:.leading,spacing:5) {
                        ForEach(Array(clip.files.prefix(max(1,Int((g.size.height+5)/25))).enumerated()),id:\.offset) { _,url in
                            HStack(spacing:6) {
                                Image(nsImage:NSWorkspace.shared.icon(forFile:url.path)).resizable().frame(width:20,height:20)
                                Text(url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            }
                        }
                    }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                } else {
                    Label("Preview unavailable",systemImage:"doc").foregroundStyle(.secondary)
                        .font(.caption).frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }.clipped()
        }
    }
}

struct ClipActions:View {
    @ObservedObject var model:ShelfModel
    let clip:Clip
    let current:Bool
    var body:some View {
        if !current {Button("Use for paste"){model.activate(clip)}}
        if clip.editable {Button("Edit text…"){model.handle(.edit(clip))}}
        Button("Pin in separate window"){model.handle(.pin(clip))}
        if clip.isPhoto {
            Button("Open in Imspect"){model.handle(.inspect(clip))}
            Button("Crop image…"){model.handle(.crop(clip))}
        }
        if let file=clip.files.first {
            Button("Reveal in Finder") {NSWorkspace.shared.activateFileViewerSelecting([file])}
        }
        if clip.kind == .link,let url=URL(string:clip.text) {
            Button("Open link"){NSWorkspace.shared.open(url)}
        }
        Divider()
        Button(current ? "Remove and empty clipboard":"Remove from shelf",role:.destructive){model.remove(clip)}
    }
}

struct MiniMenu<Content:View>:View {
    let name:String
    var symbol="ellipsis"
    @ViewBuilder var content:()->Content
    var body:some View {
        Menu {content()} label:{
            Image(systemName:symbol).font(.system(size:13,weight:.medium))
                .foregroundStyle(Color.muted).frame(width:22,height:24).contentShape(Rectangle())
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help(name).accessibilityLabel(name)
    }
}

struct Tile:View {
    @ObservedObject var model:ShelfModel
    let clip:Clip
    var current=false
    @State private var hovered=false
    var body:some View {
        GeometryReader {geo in
            let small=geo.size.height<89
            let width=geo.size.width
            let inset:CGFloat=small ? 6:10
            let tiny=geo.size.height<62
            VStack(alignment:.leading,spacing:small ? 1:5) {
                if !tiny || current {
                    HStack(spacing:2) {
                        if current {
                            Image(systemName:"doc.on.clipboard.fill").foregroundStyle(Color.sea)
                            Text("Paste box").font(.system(size:12,weight:.semibold)).foregroundStyle(Color.sea)
                                .padding(.leading,2)
                            if width>270 {
                                Text("⌘V").font(.system(size:11,weight:.medium,design:.rounded))
                                    .foregroundStyle(Color.sea).padding(.horizontal,5).padding(.vertical,2)
                                    .background(Color.sea.opacity(0.1),in:RoundedRectangle(cornerRadius:4)).padding(.leading,3)
                            }
                        } else {
                            Button {model.activate(clip)} label:{
                                HStack(spacing:5) {
                                    Image(systemName:hovered ? "doc.on.clipboard" : clip.kind.icon)
                                    if width>128 {Text(hovered && width>151 ? "Use for paste" : clip.label).lineLimit(1)}
                                }
                                .font(.system(size:11,weight:.medium))
                                .foregroundStyle(hovered ? Color.sea : Color.muted)
                                .frame(minHeight:23)
                            }.buttonStyle(.plain).accessibilityLabel("Use for paste").help("Use for paste")
                        }
                        Spacer(minLength:0)
                        if clip.editable && (current || width>140) {
                            ToolButton("pencil","Edit text"){model.handle(.edit(clip))}
                        }
                        if clip.isPhoto && (current || width>137) {
                            if current && width>314 {
                                ToolButton("crop","Crop image"){model.handle(.crop(clip))}
                            }
                            ToolButton("arrow.up.forward.app","Imspect",caption:current && width>348) {model.handle(.inspect(clip))}
                        }
                        if current || width>96 {
                            ToolButton("pin","Pin in separate window"){model.handle(.pin(clip))}
                        }
                        MiniMenu(name:"Item actions") {ClipActions(model:model,clip:clip,current:current)}
                    }.lineLimit(1).frame(height:22)
                }
                HStack(spacing:1) {
                    if current {
                        ClipPreview(clip:clip,large:true)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if clip.editable {model.handle(.edit(clip))}
                                else if clip.isPhoto {model.handle(.inspect(clip))}
                                else {model.handle(.pin(clip))}
                            }
                            .onDrag {clip.provider()}
                            .help(clip.editable ? "Edit text" : (clip.isPhoto ? "Open in Imspect":"Pin this item"))
                            .accessibilityAddTraits(.isButton)
                    } else {
                        // Route in-window drags directly, so images and file groups
                        // use the same hit target and never touch the system drag board.
                        ClipPreview(clip:clip)
                            .allowsHitTesting(false)
                            .overlay {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture {model.activate(clip)}
                                    .simultaneousGesture(
                                        DragGesture(minimumDistance:5,coordinateSpace:.named("shelf"))
                                            .onChanged { model.dragging=$0.location }
                                            .onEnded { model.endDrag(clip,at:$0.location) }
                                    )
                            }
                            .help("Click to use for paste, or drag into the paste box")
                            .accessibilityElement(children:.combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction {model.activate(clip)}
                            .onDisappear {if model.dragging != nil {model.dragging=nil}}
                    }
                    if tiny && !current {
                        MiniMenu(name:"Item actions") {ClipActions(model:model,clip:clip,current:false)}
                    }
                }
            }
            .padding(.horizontal,inset).padding(.top,small ? 3:7).padding(.bottom,inset)
            .frame(width:width,height:geo.size.height,alignment:.topLeading)
            .background(Color.card.opacity(current ? 1:0.86))
            .overlay(alignment:.top){
                if current { Color.sea.opacity(0.06).frame(height:small ? 26:32).allowsHitTesting(false) }
            }
            .clipShape(RoundedRectangle(cornerRadius:11))
            .overlay{ RoundedRectangle(cornerRadius:11).stroke(current || hovered ? Color.sea.opacity(hovered ? 0.9:0.57) : Color.ink.opacity(0.12),lineWidth:current ? 1.4:1).allowsHitTesting(false) }
            .contextMenu { ClipActions(model:model,clip:clip,current:current) }
            .onHover{hovered=$0}
        }
    }
}

struct PasteWell:View {
    @ObservedObject var model:ShelfModel
    var dropping:Bool {model.dragging.map {model.pasteFrame.contains($0)} ?? false}
    var body:some View {
        ZStack {
            if let active=model.shelf.current {
                Tile(model:model,clip:active,current:true).id(active.revision)
            } else {
                GeometryReader {g in
                    VStack(spacing:7) {
                        if g.size.height>=142 {Image(systemName:"doc.on.clipboard").font(.system(size:30,weight:.light)).foregroundStyle(Color.sea)}
                        Text(model.paused ? "Capture paused" : (model.emptyMessage.isEmpty || model.emptyMessage=="Clipboard empty" ? "Copy with ⌘C" : model.emptyMessage))
                            .font(.system(size:14,weight:.semibold)).multilineTextAlignment(.center)
                        if g.size.height>=72 {
                            Text(model.paused ? "Shelf items are still available." : "Your next copy appears in the paste box.")
                                .font(.system(size:12)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                    }.padding(7).frame(maxWidth:.infinity,maxHeight:.infinity)
                        .background(Color.sea.opacity(0.04),in:RoundedRectangle(cornerRadius:11))
                        .overlay{RoundedRectangle(cornerRadius:11).strokeBorder(Color.sea.opacity(0.44),style:StrokeStyle(lineWidth:1.2,dash:[5,4]))}
                }
            }
            if dropping {
                RoundedRectangle(cornerRadius:11).fill(Color.card.opacity(0.94))
                    .overlay { Label("Drop to use for paste",systemImage:"doc.on.clipboard").foregroundStyle(Color.sea).font(.headline) }
                    .overlay {RoundedRectangle(cornerRadius:11).stroke(Color.sea,lineWidth:2)}
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(of:proxy.frame(in:.named("shelf")),initial:true) { _,frame in model.pasteFrame=frame }
            }
        }
    }
}

struct ShelfGrid:View {
    @ObservedObject var model:ShelfModel
    var body: some View {
        GeometryReader {geo in
            let cols=Self.columns(model.slots,size:geo.size)
            let rows=model.slots/cols
            let gap:CGFloat=7
            let w=max(1,(geo.size.width-gap*CGFloat(cols-1))/CGFloat(cols))
            let h=max(1,(geo.size.height-gap*CGFloat(rows-1))/CGFloat(rows))
            let items=model.visible
            ZStack(alignment:.topLeading) {
                ForEach(0..<model.slots,id:\.self) { index in
                    Group {
                        if index<items.count {
                            Tile(model:model,clip:items[index]).id(items[index].revision)
                        } else {
                            RoundedRectangle(cornerRadius:11).fill(Color.primary.opacity(0.024))
                                .overlay {RoundedRectangle(cornerRadius:11).stroke(Color.primary.opacity(0.07))}
                        }
                    }
                    .frame(width:w,height:h)
                    .offset(x:CGFloat(index%cols)*(w+gap),y:CGFloat(index/cols)*(h+gap))
                }
            }.frame(width:geo.size.width,height:geo.size.height,alignment:.topLeading)
        }
    }
    static func columns(_ slots:Int,size:CGSize)->Int {
        if slots==1 {return 1}
        if slots==2 {return size.width/size.height>1.36 ? 2:1}
        if size.width>650 && size.width/size.height>3.1 {return 4}
        if size.height>510 && size.width/size.height<0.68 {return 1}
        return 2
    }
}

struct ShelfSettings:View {
    @ObservedObject var model:ShelfModel
    @State private var count:Int=30
    @Environment(\.dismiss) var dismiss
    var body:some View {
        VStack(alignment:.leading,spacing:13) {
            Text("Clipboard history").font(.headline)
            HStack(spacing:7) {
                Text("Keep the last")
                TextField("",value:$count,format:.number).textFieldStyle(.roundedBorder)
                    .frame(width:52).multilineTextAlignment(.trailing)
                    .accessibilityLabel("Number of copies to keep").onSubmit{commit()}
                Stepper("",value:$count,in:1...200).labelsHidden()
                Text("items")
            }
            Text("1–200 items including the paste box, up to 256 MB. Older items are removed first.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            Toggle("Keep history after quitting",isOn:Binding(get:{model.remember},set:{model.setRemember($0)}))
            Text(model.remember ? "Copies are saved locally in Application Support. Switching this off erases the saved history." : "Copies and notes stay in memory until you quit. Pins last until closed or cleared.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Divider()
            Picker("Show shelf", selection: Binding(
                get: { model.shortcut },
                set: { _ = model.chooseShortcut($0) }
            )) {
                ForEach(ShelfShortcut.allCases, id: \.self) { choice in
                    Text(choice.label).accessibilityLabel(choice.spokenName).tag(choice)
                }
            }.help("Bring the shelf to the front from any app")
            if let warning = model.shortcutWarning {
                Text(warning).font(.caption).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)
            } else {
                Text("Works from any app while ClipShelf is running.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
            HStack {Spacer();Button("Done"){commit()}.keyboardShortcut(.defaultAction)}
        }.padding(16).frame(width:276).onAppear {count=model.shelf.keep}
    }
    private func commit(){model.keep(count);dismiss()}
}

struct ShelfView:View {
    @ObservedObject var model:ShelfModel
    @State private var settings=false
    var body:some View {
        GeometryReader {geo in
            let narrow=geo.size.width<347
            let short=geo.size.height<335
            let inset:CGFloat=narrow ? 9:13
            let space:CGFloat=short ? 5:9
            let width=geo.size.width-2*inset
            let room=max(80,geo.size.height-29-26-2*space-7)
            let otherCount=model.shelf.others.count
            let split=width>675 && width/room>1.6 && otherCount>0
            VStack(spacing:space) {
                HStack(spacing:4) {
                    ToolButton(model.paused ? "play.fill":"pause.fill",model.paused ? "Resume":"Auto-copy",active:!model.paused,caption:true) { model.togglePause() }
                        .help(model.paused ? "Resume capturing new copies" : "Pause automatic clipboard capture")
                    ToolButton(model.onTop ? "pin.fill":"pin","On top",active:model.onTop,caption:!narrow) {model.onTop.toggle()}
                    Spacer(minLength:0)
                    ToolButton("square.and.pencil","New note") {model.handle(.edit(nil))}
                    MiniMenu(name:"Capture screen area",symbol:"viewfinder") {
                        Button("Copy screen area…"){model.handle(.capture(live:false))}
                        Button("Pin live screen area…"){model.handle(.capture(live:true))}
                    }
                }.frame(height:29)
                if otherCount==0 {
                    PasteWell(model:model)
                } else if split {
                    HStack(spacing:12) {
                        PasteWell(model:model).frame(width:width*0.40)
                        VStack(spacing:space){historyBar(narrow:false);ShelfGrid(model:model)}
                    }
                } else {
                    let well=max(62,(room-28-2*space)*(model.slots==4 ? 0.36:0.45))
                    PasteWell(model:model).frame(height:well)
                    historyBar(narrow:narrow)
                    ShelfGrid(model:model)
                }
                HStack(spacing:2) {
                    Button {settings.toggle()} label:{
                        HStack(spacing:4){Image(systemName:"slider.horizontal.3");Text("\(model.shelf.items.count) / \(model.shelf.keep)").monospacedDigit()}
                    }
                    .buttonStyle(SoftButton(active:settings))
                    .help("History, saving and global shortcut").accessibilityLabel("Shelf settings")
                    .popover(isPresented:$settings,arrowEdge:.bottom){ShelfSettings(model:model)}
                    if !narrow {
                        Text(model.remember ? "Saved locally":"In memory").font(.caption).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength:1)
                    Button {model.handle(.clear)} label:{Label("Clear all",systemImage:"trash")}
                        .buttonStyle(SoftButton(active:false))
                }.frame(height:26)
            }
            .padding(.horizontal,inset).padding(.top,2).padding(.bottom,5)
            .frame(width:geo.size.width,height:geo.size.height)
            .background(Color.canvas)
            .overlay(alignment:.topLeading) {
                if let point=model.dragging {
                    Image(systemName:"doc.on.clipboard.fill").font(.system(size:17))
                        .foregroundStyle(Color.sea).padding(8)
                        .background(.regularMaterial,in:Circle()).shadow(radius:3)
                        .position(x:point.x+12,y:point.y+10)
                        .allowsHitTesting(false)
                }
            }
            .coordinateSpace(name:"shelf")
            .overlay(alignment:.bottom) {
                if let notice=model.notice {
                    Text(notice).multilineTextAlignment(.center).foregroundStyle(Color(nsColor:.controlBackgroundColor))
                        .font(.callout).padding(10).background(Color(nsColor:.labelColor),in:RoundedRectangle(cornerRadius:10))
                        .padding(.horizontal,12).padding(.bottom,36).allowsHitTesting(false)
                }
            }
        }
        .tint(.sea)
    }
    @ViewBuilder func historyBar(narrow:Bool) -> some View {
        HStack(spacing:3) {
            Text("Shelf").font(.system(size:12,weight:.semibold)).foregroundColor(.ink)
            if !narrow {Text("\(model.shelf.others.count)").font(.caption).foregroundStyle(.secondary)}
            Spacer(minLength:0)
            HStack(spacing:0) {
                ForEach([1,2,4],id:\.self) { n in
                    Button {model.slots=n} label: {
                        Text("\(n)").font(.system(size:11,weight:.semibold)).frame(width:23,height:19)
                            .background(RoundedRectangle(cornerRadius:5).fill(model.slots==n ? Color.card : Color.clear))
                            .foregroundStyle(model.slots==n ? Color.sea : Color.muted)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Show \(n) shelf item\(n==1 ? "" : "s") per page")
                }
            }.padding(2).background(Color.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:7))
            if model.pageCount>1 {
                ToolButton("chevron.left","Newer"){model.flip(-1)}.disabled(model.position==0).opacity(model.position==0 ? 0.35:1)
                Text("\(model.position+1)/\(model.pageCount)").font(.system(size:11)).monospacedDigit().foregroundStyle(.secondary)
                ToolButton("chevron.right","Older"){model.flip(1)}.disabled(model.position==model.pageCount-1).opacity(model.position==model.pageCount-1 ? 0.35:1)
            }
        }.frame(height:26)
    }
}
