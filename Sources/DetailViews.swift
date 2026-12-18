import SwiftUI
import AppKit

struct NoteEditor:View {
    let original:Clip?
    let save:(String,Bool)->Void
    let close:()->Void
    @State private var text:String
    @FocusState private var focused:Bool
    init(original:Clip?,save:@escaping(String,Bool)->Void,close:@escaping()->Void) {
        self.original=original;self.save=save;self.close=close
        _text=State(initialValue:original?.text ?? "")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            TextEditor(text:$text)
                .font(.system(size:15)).lineSpacing(3)
                .focused($focused).padding(6)
                .background(Color.card,in:RoundedRectangle(cornerRadius:8))
                .overlay{RoundedRectangle(cornerRadius:8).stroke(Color.primary.opacity(0.13))}
                .overlay(alignment:.topLeading) {
                    if text.isEmpty { Text("Write a note…").font(.system(size:15)).padding(.horizontal,11).padding(.vertical,6)
                            .foregroundStyle(.tertiary).allowsHitTesting(false) }
                }
                .onAppear { DispatchQueue.main.async {focused=true} }
            HStack(spacing:8) {
                Text("Plain text").font(.caption).foregroundStyle(.secondary)
                Spacer(minLength:1)
                Button("Cancel"){close()}.keyboardShortcut(.cancelAction)
                if original != nil {
                    Button("Save"){save(text,false)}.keyboardShortcut("s",modifiers:.command).disabled(text.isEmpty)
                }
                Button("Save & use"){save(text,true)}
                    .keyboardShortcut(.return,modifiers:.command)
                    .buttonStyle(.borderedProminent).disabled(text.isEmpty)
            }
        }
        .padding(14).background(Color.canvas).tint(.sea)
    }
}

// Keep both the selection and the first click in image coordinates. This
// also lets the user resize the window between the two corner clicks.
struct CropSelection {
    var selected=CGRect.zero
    var firstCorner:CGPoint?

    func marker(in frame:CGRect,source:CGSize) -> CGPoint? {
        guard let point=firstCorner else {return nil}
        return CGPoint(x:frame.minX+point.x*frame.width/source.width,
                       y:frame.minY+point.y*frame.height/source.height)
    }

    mutating func move(from start:CGPoint,to end:CGPoint,ended:Bool,in frame:CGRect,source:CGSize) {
        guard !frame.isEmpty else {return}
        if hypot(end.x-start.x,end.y-start.y)>3 {
            firstCorner=nil
            let box=CGRect(x:start.x,y:start.y,width:end.x-start.x,height:end.y-start.y)
            selected=Bitmap.pixelRect(box,in:frame,source:source)
        } else if ended {
            if let a=marker(in:frame,source:source) {
                let box=CGRect(x:a.x,y:a.y,width:end.x-a.x,height:end.y-a.y)
                selected=Bitmap.pixelRect(box,in:frame,source:source)
                firstCorner=nil
            } else if frame.contains(end) {
                selected = .zero
                firstCorner=CGPoint(x:(end.x-frame.minX)*source.width/frame.width,
                                    y:(end.y-frame.minY)*source.height/frame.height)
            }
        }
    }
}

struct PixelFields:View {
    let source:CGSize
    let apply:(CGRect)->Void
    @State private var x:String
    @State private var y:String
    @State private var w:String
    @State private var h:String

    init(_ rect:CGRect,source:CGSize,apply:@escaping(CGRect)->Void) {
        self.source=source
        self.apply=apply
        _x=State(initialValue:String(Int(rect.minX)))
        _y=State(initialValue:String(Int(rect.minY)))
        _w=State(initialValue:String(Int(rect.width)))
        _h=State(initialValue:String(Int(rect.height)))
    }

    static func validate(_ x:String,_ y:String,_ w:String,_ h:String,in size:CGSize)->CGRect? {
        guard let x=Int(x),let y=Int(y),let w=Int(w),let h=Int(h),
              x>=0,y>=0,w>0,h>0,w<=Int(size.width),h<=Int(size.height),
              x<=Int(size.width)-w,y<=Int(size.height)-h else {return nil}
        return CGRect(x:x,y:y,width:w,height:h)
    }
    private var valid:CGRect? { Self.validate(x,y,w,h,in:source) }
    private func number(_ label:String,_ name:String,_ value:Binding<String>)->some View {
        HStack(spacing:4) {
            Text(label).foregroundStyle(.secondary)
            TextField("",text:value).accessibilityLabel(name)
                .textFieldStyle(.roundedBorder).frame(minWidth:41,maxWidth:66)
                .monospacedDigit().onSubmit{if let rect=valid {apply(rect)}}
        }
    }
    var body:some View {
        VStack(spacing:4) {
            HStack(spacing:10) {
                number("X","Left pixel",$x)
                number("Y","Top pixel",$y)
                number("W","Width in pixels",$w)
                number("H","Height in pixels",$h)
                Button("Apply"){if let rect=valid {apply(rect)}}.disabled(valid==nil)
            }
            Text(valid == nil ? "Keep the crop inside the image." : "X and Y start at zero in the upper left.")
                .foregroundStyle(.secondary).font(.caption)
        }.controlSize(.small)
    }
}

struct CropEditor:View {
    let image:CGImage
    let finish:(Clip,Bool)->Void
    let close:()->Void
    @State private var selection=CropSelection()
    @State private var precise=false
    private var selected:CGRect {selection.selected}
    private var firstCorner:CGPoint? {selection.firstCorner}
    var source:CGSize{CGSize(width:image.width,height:image.height)}
    private func submit(_ inspect:Bool) {
        let rect=selected.isEmpty ? CGRect(origin:.zero,size:source):selected
        guard let crop=image.cropping(to:rect),let data=Bitmap.png(crop) else {NSSound.beep();return}
        finish(Clip.image(data),inspect)
    }
    var body:some View {
        VStack(spacing:10) {
            HStack {
                Text(precise ? "Exact crop" : (firstCorner == nil ? "Drag or click two corners to crop" : "Click the opposite corner")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                let size=selected.isEmpty ? source:selected.size
                Button {precise.toggle()} label:{
                    HStack(spacing:4) {
                        Text("\(Int(size.width)) × \(Int(size.height)) px").monospacedDigit().font(.callout)
                        Image(systemName:precise ? "chevron.up":"chevron.down").font(.caption)
                    }.foregroundStyle(Color.sea).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Set an exact crop in pixels")
                .accessibilityLabel("Exact crop, \(Int(size.width)) by \(Int(size.height)) pixels")
            }
            if precise {
                PixelFields(selected.isEmpty ? CGRect(origin:.zero,size:source):selected,source:source) { rect in
                    selection=CropSelection(selected:rect)
                    precise=false
                }
            }
            GeometryReader {geo in
                let frame=Bitmap.aspect(size:source,in:CGRect(origin:.zero,size:geo.size))
                let scale=frame.width/source.width
                let hit=CGRect(x:frame.minX+selected.minX*scale,y:frame.minY+selected.minY*scale,width:selected.width*scale,height:selected.height*scale)
                ZStack(alignment:.topLeading) {
                    Color.black.opacity(0.10)
                    Image(decorative:image,scale:1).resizable().aspectRatio(contentMode:.fit)
                        .frame(width:frame.width,height:frame.height).position(x:frame.midX,y:frame.midY)
                    if !selected.isEmpty {
                        Path{path in path.addRect(frame);path.addRect(hit)}
                            .fill(Color.black.opacity(0.5),style:FillStyle(eoFill:true))
                        Path {path in path.addRect(hit)}.stroke(Color.white,lineWidth:1.5)
                    }
                }
                .contentShape(Rectangle())
                .allowsHitTesting(!precise)
                .gesture(DragGesture(minimumDistance:0)
                    .onChanged {event in
                        selection.move(from:event.startLocation,to:event.location,ended:false,in:frame,source:source)
                    }
                    .onEnded {event in
                        selection.move(from:event.startLocation,to:event.location,ended:true,in:frame,source:source)
                    })
                .overlay(alignment:.topLeading) {
                    if let p=selection.marker(in:frame,source:source) {
                        Circle().fill(Color.sea).overlay(Circle().stroke(Color.white,lineWidth:1.5))
                            .frame(width:10,height:10).position(p).allowsHitTesting(false)
                    }
                }
                .onHover {isIn in if isIn {NSCursor.crosshair.push()} else {NSCursor.pop()}}
                .clipShape(RoundedRectangle(cornerRadius:6))
            }
            HStack {
                Button("Reset"){selection=CropSelection();precise=false}.disabled(!precise && selected.isEmpty && firstCorner==nil)
                Spacer()
                Button("Cancel"){close()}.keyboardShortcut(.cancelAction)
                Button("Open in Imspect"){submit(true)}.disabled(firstCorner != nil || precise)
                Button("Copy to shelf"){submit(false)}.disabled(firstCorner != nil || precise).keyboardShortcut(.defaultAction)
            }
        }.padding(13).tint(.sea).background(Color.canvas)
    }
}

final class PinState:ObservableObject {
    @Published var clip:Clip?
    @Published var frame:CGImage?
    @Published var overlay:String?
    @Published var opacity:Double=1
    @Published var live:Bool
    @Published var locked=false
    var feed:LiveSource?
    weak var window:NSWindow?
    private var fade:DispatchWorkItem?
    var changed:()->Void = {}
    init(_ clip:Clip?=nil) {self.clip=clip;self.live=clip==nil}
    func item()->Clip? {
        if let clip=clip {return clip}
        if let frame=frame,let bytes=Bitmap.png(frame) {return Clip.image(bytes)}
        return nil
    }
    func flash(_ text:String) {
        fade?.cancel();overlay=text
        let next=DispatchWorkItem{[weak self] in self?.overlay=nil}
        fade=next
        DispatchQueue.main.asyncAfter(deadline:.now()+2.8,execute:next)
    }
    func freeze() {
        guard let value=item() else {return}
        feed?.stop();feed=nil;clip=value;frame=nil;live=false
        window?.title="Pinned image"
        changed()
    }
    func setClickThrough(_ value:Bool) {
        locked=value
        window?.ignoresMouseEvents=value
        if value {flash("Unlock pins from the ClipShelf menu bar icon.")}
        else {overlay=nil}
        changed()
    }
    func finish(){feed?.stop();feed=nil;frame=nil;fade?.cancel()}
}

struct PinView:View {
    @ObservedObject var pin:PinState
    let model:ShelfModel
    var body:some View {
        VStack(spacing:0) {
            ZStack {
                Color.card
                if let frame=pin.frame {
                    Image(decorative:frame,scale:1).resizable().scaledToFit()
                } else if let clip=pin.clip {
                    if clip.editable {
                        ScrollView {
                            Text(verbatim:clip.text).font(.system(size:15)).lineSpacing(3)
                                .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                                .padding(12)
                        }
                    } else {ClipPreview(clip:clip,large:true).padding(5)}
                } else {ProgressView().controlSize(.small)}
                if let note=pin.overlay {
                    Text(note).font(.callout).multilineTextAlignment(.center).padding(10)
                        .background(.regularMaterial,in:RoundedRectangle(cornerRadius:10)).padding(7)
                }
            }
            if !pin.locked {
                Divider()
                HStack(spacing:4) {
                    ToolButton("doc.on.clipboard","Use for paste") {
                        if let c=pin.item(){model.activate(c);pin.flash("Ready to paste")}
                    }
                    if pin.live {
                        ToolButton("pause.fill","Freeze live view"){pin.freeze()}
                    } else if let item=pin.clip,item.editable {
                        ToolButton("pencil","Edit note"){model.handle(.edit(item))}
                    }
                    if pin.live || pin.clip?.isPhoto==true {
                        ToolButton("arrow.up.forward.app","Open in Imspect"){
                            if let c=pin.item(){ model.handle(.inspect(c)) }
                        }
                    }
                    Spacer(minLength:0)
                    Slider(value:$pin.opacity,in:0.2...1.0)
                        .frame(minWidth:42,idealWidth:75,maxWidth:120)
                        .controlSize(.small).help("Opacity").accessibilityLabel("Opacity")
                        .onChange(of:pin.opacity) {_,value in pin.window?.alphaValue=value}
                    ToolButton("cursorarrow.rays","Click through this pin. Unlock from the menu bar."){
                        pin.setClickThrough(true)
                    }
                }.padding(.horizontal,6).padding(.vertical,4)
            }
        }.tint(.sea).background(Color.canvas)
    }
}
