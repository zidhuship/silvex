// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI

typealias LocalState<Value> = SwiftUI.State<Value>

// Black, as the website is, and one kind of button: a round pill. The main action is the white one (`blue` in the code).
/// Telegram's round mark: a white paper plane on its blue.
struct TelegramMark: View {
    var size:CGFloat = 17
    var body: some View {
        Circle().fill(LinearGradient(colors:[Color(rgb:0x2AABEE),Color(rgb:0x229ED9)],startPoint:.top,endPoint:.bottom))
            .overlay(Image(systemName:"paperplane.fill").font(.system(size:size*0.52,weight:.semibold)).foregroundStyle(.white).offset(x:-size*0.04,y:size*0.03))
            .frame(width:size,height:size).accessibilityHidden(true)
    }
}

extension Color {
    init(rgb: UInt32) {
        self.init(.sRGB, red: Double((rgb>>16)&255)/255, green: Double((rgb>>8)&255)/255,
                  blue: Double(rgb&255)/255, opacity:1)
    }
    static let ground = Color(rgb:0x000000)
    static let well = Color(rgb:0x121214)
    static let paper = Color(rgb:0xF5F5F7)
    static let soft = Color(rgb:0xA1A1A8)
    static let signal = Color(rgb:0x5670FF)
    static let accentBlue = Color(rgb:0x8B9DFF) // signal, light enough for small symbols on black
}

struct GlassFill<S:InsettableShape>: View {
    let shape:S
    var blue = false
    var lit = false
    var body:some View {
        ZStack {
            if blue {
                shape.fill(lit ? Color.white:Color(rgb:0xF0F0F2))
            } else {
                shape.fill(.white.opacity(lit ? 0.18:0.11))
                shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.20),.white.opacity(0.06)],startPoint:.top,endPoint:.bottom))
            }
        }.compositingGroup().shadow(color:.black.opacity(0.35),radius:4,y:2)
    }
}

struct GlassStyle: ButtonStyle {
    enum Size { case regular, large }
    var blue = false
    var size = Size.regular
    var round = false
    var wide = false // as wide as the place it stands in
    func makeBody(configuration:Configuration) -> some View { Face(configuration:configuration,blue:blue,size:size,round:round,wide:wide) }
    private struct Face: View {
        let configuration:Configuration
        let blue:Bool
        let size:Size
        let round:Bool
        let wide:Bool
        @LocalState private var hover = false
        @Environment(\.isEnabled) private var enabled
        var body:some View {
            let height:CGFloat = size == .large ? 56:34
            configuration.label.font(.system(size:size == .large ? 18:13,weight:.semibold)).lineLimit(1)
                .foregroundStyle(blue ? Color.black : Color.paper)
                .padding(.horizontal,round ? 0 : size == .large ? 34:16).frame(width:round ? height:nil,height:height).frame(maxWidth:wide ? .infinity:nil)
                .background(GlassFill(shape:Capsule(),blue:blue,lit:hover && enabled))
                .contentShape(Capsule()).fixedSize(horizontal:!wide,vertical:true)
                .opacity(enabled ? 1:0.42).brightness(configuration.isPressed ? -0.12:0)
                .onHover { hover = $0 }
        }
    }
}

struct GlassPicker<Value:Hashable>: View {
    let choices:[(Value,String)]
    @Binding var selected:Value?
    var height:CGFloat = 32
    var width:CGFloat? = nil
    var size:CGFloat = 13
    var hint:(Value) -> String = { _ in "" }
    @Environment(\.isEnabled) private var enabled
    var body:some View {
        HStack(spacing:2) {
            ForEach(choices,id:\.0) { choice in
                let on = selected == choice.0
                Button { selected = choice.0 } label: {
                    Text(tr:choice.1).font(.system(size:size,weight:.semibold)).lineLimit(1).foregroundStyle(on ? Color.paper:Color.soft)
                        .padding(.horizontal,width == nil ? 16:0).frame(width:width,height:height)
                        .background { if on { GlassFill(shape:Capsule()) } }.contentShape(Capsule())
                }.buttonStyle(.plain).help(tr(hint(choice.0))).accessibilityAddTraits(on ? .isSelected:[])
            }
        }.padding(4).background { ZStack { Capsule().fill(Color.well); Capsule().strokeBorder(LinearGradient(colors:[Color.paper.opacity(0.12),Color.paper.opacity(0.08)],startPoint:.top,endPoint:.bottom)) }.compositingGroup() }
            .fixedSize().opacity(enabled ? 1:0.42)
    }
}

extension GlassPicker {
    init(_ selected:Binding<Value>,_ choices:[(Value,String)],height:CGFloat = 26) {
        self.init(choices:choices,selected:Binding(get:{selected.wrappedValue},set:{ if let value = $0 { selected.wrappedValue = value } }),height:height)
    }
}

extension View {
    /// The flat surface everything sits on.
    func card(_ radius:CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        return background(Color.well,in:shape).overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.13),.white.opacity(0.06)],startPoint:.top,endPoint:.bottom)))
    }
    func glassButton(blue:Bool = false) -> some View { buttonStyle(GlassStyle(blue:blue)) }
    @ViewBuilder func glassPanel(_ radius:CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        background(Color.ground,in:shape).background(GlassFill(shape:shape)).foregroundStyle(Color.paper)
    }
    /// The system's own Liquid Glass, which bends what is behind it. Before macOS 26, a blurred panel with the same rim.
    @ViewBuilder func liquidGlass(_ radius:CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius,style:.continuous)
        if CommandLine.arguments.count > 3, CommandLine.arguments[1] == "--preview" {
            // A window that draws itself to a file has no glass. See App.swift.
            background(Color.well,in:shape).overlay(shape.strokeBorder(.white.opacity(0.10)))
        } else if #available(macOS 26, *) {
            glassEffect(.regular.tint(Color.well.opacity(0.35)),in:shape)
        } else {
            background(.ultraThinMaterial,in:shape).overlay(shape.strokeBorder(.white.opacity(0.16)))
        }
    }
}

/// Whether a view is one line of a card. See Cards.
private struct LineKey: ContainerValueKey { static let defaultValue = false }
extension ContainerValues { var isLine:Bool { get { self[LineKey.self] } set { self[LineKey.self] = newValue } } }

/// Lines that follow each other share one card, as in System Settings. Everything else stands alone.
struct Cards<Content:View>: View {
    @ViewBuilder var content:Content
    private struct Block: Identifiable { let id:Int; let card:Bool; var range:Range<Int> }
    private func blocks(_ all:SubviewsCollection) -> [Block] {
        var out = [Block]()
        for i in all.indices {
            let line = all[i].containerValues.isLine
            if line, let last = out.last, last.card { out[out.count-1].range = last.range.lowerBound..<(i+1) }
            else { out.append(Block(id:i,card:line,range:i..<(i+1))) }
        }
        return out
    }
    var body:some View {
        Group(subviews:content) { all in
            VStack(alignment:.leading,spacing:0) {
                ForEach(blocks(all)) { block in
                    if block.card {
                        VStack(spacing:0) {
                            ForEach(Array(block.range),id:\.self) { i in
                                if i > block.range.lowerBound { Hairline().padding(.horizontal,18) }
                                all[i].padding(.horizontal,18)
                            }
                        }.card(16).padding(.top,10)
                    } else { all[block.range.lowerBound] }
                }
            }
        }
    }
}

struct PageView<Actions:View,Content:View>: View {
    let title:String
    let detail:String
    var sticker:StickerKind? = nil
    @ViewBuilder var actions:Actions
    @ViewBuilder var content:Content
    var body:some View {
        VStack(spacing:0) {
            HStack(alignment:.center,spacing:18) {
                if let sticker { Sticker(kind:sticker,size:52,turn:-7).frame(width:62,height:58) }
                VStack(alignment:.leading,spacing:4) {
                    Text(tr:title).font(.system(size:34,weight:.bold)).tracking(-0.8)
                    Text(tr:detail).font(.system(size:13)).foregroundStyle(Color.soft).lineLimit(2).fixedSize(horizontal:false,vertical:true)
                }
                Spacer(minLength:20)
                HStack(spacing:10) { actions }
            }.padding(.top,46).padding(.bottom,16)
            ScrollView {
                Cards { content }.padding(.top,2).padding(.bottom,36).padding(.trailing,14)
            }.padding(.trailing,-14)
        }.frame(maxWidth:900).frame(maxWidth:.infinity).padding(.horizontal,34)
    }
}

struct Hairline: View {
    var body:some View { Rectangle().fill(Color.paper.opacity(0.08)).frame(height:1) }
}

struct Heading: View {
    let title:String
    var symbol:String? = nil
    init(_ title:String,_ symbol:String? = nil) { self.title = title; self.symbol = symbol }
    private static let tones:[String:UInt32] = [
        "globe":0x0A84FF,"cpu.fill":0x6E6E73,"externaldrive.fill":0x5E5CE6,"info.circle.fill":0x8E8E93,"sparkles.tv":0x5670FF,"wand.and.stars":0xBF5AF2,
        "camera.filters":0xFF375F,"sun.max.fill":0xFF9F0A,"water.waves":0x32ADE6,"building.2.fill":0x30B158,"macwindow":0x0A84FF,"gamecontroller.fill":0x8F6BFF,
        "clock.fill":0xFF9F0A,"forward.frame.fill":0x30B158,"l.joystick.fill":0x6E6E73,"computermouse.fill":0x32ADE6,"keyboard.fill":0x5E5CE6,"tray.full.fill":0x0A84FF,"checkmark.seal.fill":0x30B158,"puzzlepiece.extension.fill":0xFF4F9A,"slider.horizontal.3":0x6E6E73,"shippingbox.fill":0xBF5AF2]
    var body:some View {
        HStack(spacing:10) {
            if let symbol { Picture(symbol:symbol,color:Color(rgb:Self.tones[symbol] ?? 0x5670FF),size:24) }
            Text(tr:title).font(.system(size:18,weight:.semibold)).tracking(-0.2)
        }.padding(.top,30).padding(.bottom,2).accessibilityAddTraits(.isHeader)
    }
}

/// One setting. `reset` shows a way back when the value differs from what Silvex or the preset would use.
struct Row<Control:View>: View {
    let title:String
    var detail:String? = nil
    var reset:(() -> Void)? = nil
    @ViewBuilder var control:Control
    var body:some View {
        HStack(alignment:.center,spacing:18) {
            VStack(alignment:.leading,spacing:3) {
                Text(tr:title).font(.system(size:14,weight:.medium))
                if let detail { Text(tr:detail).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(2).truncationMode(.middle).fixedSize(horizontal:false,vertical:true) }
            }
            Spacer(minLength:12)
            HStack(spacing:8) {
                if let reset {
                    Button(action:reset) { Image(systemName:"arrow.uturn.backward").font(.system(size:11,weight:.bold)).foregroundStyle(Color.accentBlue).frame(width:24,height:24).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help(tr("Changed by you. Click to undo.")).accessibilityLabel(tr("Undo your change to \(title)"))
                }
                control
            }.labelsHidden().fixedSize()
        }.padding(.vertical,11).frame(minHeight:54).containerValue(\.isLine,true)
    }
}

struct Figure: View {
    let name:String
    let value:String
    var size:CGFloat = 34
    var body:some View {
        VStack(alignment:.leading,spacing:2) {
            Text(tr:value).font(.system(size:size,weight:.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(tr:name).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
        }.frame(maxWidth:.infinity,alignment:.leading).accessibilityElement(children:.combine)
    }
}

struct Note: View {
    let text:String
    init(_ text:String) { self.text = text }
    var body:some View { Text(tr:text).font(.system(size:12)).foregroundStyle(Color.soft).fixedSize(horizontal:false,vertical:true).padding(.top,14) }
}

/// Keys as they look on the keyboard. "W A S D" is four keys, "Shift, Space" is two.
struct Keycaps: View {
    let text:String
    init(_ text:String) { self.text = text }
    private var keys:[String] {
        text.components(separatedBy:", ").flatMap { part -> [String] in
            let words = part.split(separator:" ").map(String.init)
            return words.allSatisfy { $0.count == 1 } || words.first == "Fn" ? words : [part]
        }
    }
    var body:some View {
        HStack(spacing:4) {
            ForEach(keys.indices,id:\.self) { i in
                let shape = RoundedRectangle(cornerRadius:6,style:.continuous)
                Text(verbatim:keys[i]).font(.system(size:12,weight:.medium)).lineLimit(1).padding(.horizontal,7).frame(minWidth:26,minHeight:24)
                    .background(Color.paper.opacity(0.09),in:shape).overlay(alignment:.bottom) { shape.strokeBorder(Color.paper.opacity(0.16)) }
            }
        }.fixedSize().environment(\.layoutDirection,.leftToRight).accessibilityElement(children:.ignore).accessibilityLabel(tr(text))
    }
}

// The maker's signature.
struct MakerLogo: View {
    private static let image = Bundle.main.url(forResource:"ZidhuXD",withExtension:"png",subdirectory:"Assets").flatMap { NSImage(contentsOf:$0) }
    var body: some View {
        if let image = Self.image {
            Image(nsImage:image).resizable().interpolation(.high).aspectRatio(contentMode:.fit).accessibilityLabel(tr("ZidhuXD"))
        }
    }
}
