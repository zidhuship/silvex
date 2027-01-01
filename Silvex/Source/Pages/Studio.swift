// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct Adjustment: View {
    let name:String
    var detail:String? = nil
    @Binding var value:Int
    let range:ClosedRange<Int>
    let step:Int
    var reset:(() -> Void)? = nil
    var body: some View {
        Row(title:name,detail:detail,reset:reset) {
            Slider(value:Binding(get:{Double(min(range.upperBound,max(range.lowerBound,value)))},
                                 set:{value = min(range.upperBound,max(range.lowerBound,Int(($0/Double(step)).rounded())*step))}),
                   in:Double(range.lowerBound)...Double(range.upperBound)).frame(width:180).accessibilityLabel(tr(name))
            Text(tr:"\(value)%").font(.system(size:13)).monospacedDigit().foregroundStyle(Color.soft).frame(width:44,alignment:.trailing)
        }
    }
}

struct GraphicsPanel: View {
    @ObservedObject var store:Store
    @LocalState private var copied = false
    var body:some View {
        if store.performanceOpen { PerformanceView(store:store) } else { settings }
    }
    private var tune:Binding<Graphics> { $store.library.graphics }
    /// A way back to the preset's own value, when the player changed it.
    private func undo(_ changed:Bool,_ back:@escaping (inout Graphics) -> Void) -> (() -> Void)? {
        guard changed, !store.locked, store.canTune else { return nil }
        return { var next = store.library.graphics; back(&next); store.library.graphics = next }
    }
    private var worldLevel:Binding<Int?> {
        Binding(get:{
            let g = store.library.graphics
            if g.viewDistance != nil || g.traffic != nil || g.crowds != nil { return nil }
            return g.lightWorld == true ? 1 : g.extraDetail == true ? 2 : 0
        },set:{ level in
            var g = store.library.graphics
            g.lightWorld = level == 1 ? true:nil
            g.extraDetail = level == 2 ? true:nil
            g.viewDistance = nil; g.traffic = nil; g.crowds = nil
            store.library.graphics = g
        })
    }
    private var why:String {
        let g = store.library.graphics
        guard store.library.automatic else { return "You chose this. Pick Automatic to let Silvex decide again." }
        let cooling = Hardware.fanless ? "no fan" : "a fan"
        return "Silvex chose \(g.title) for \(Hardware.chip), \(Hardware.memory) GB and \(cooling). Change anything below to override it."
    }
    /// A switch for something that is on, or off, unless the player says otherwise.
    private func option(_ title:String,_ detail:String,_ path:WritableKeyPath<Graphics,Bool?>,usual:Bool = true) -> some View {
        Row(title:title,detail:detail,reset:undo(store.library.graphics[keyPath:path] ?? usual != usual) { $0[keyPath:path] = nil }) {
            Toggle(tr(title),isOn:Binding(get:{store.library.graphics[keyPath:path] ?? usual},set:{store.library.graphics[keyPath:path] = $0 == usual ? nil : $0})).toggleStyle(.switch)
        }
    }
    @ViewBuilder private var fixes:some View {
        Heading("Picture fixes","wand.and.stars")
        option("Steady edges","Stops railings, wires and window bars from blinking",\.steadyEdges,usual:store.library.graphics.finished)
        option("Smooth light and shade","Clears dots on walls and grain in the shade under cars",\.smoothLight,usual:store.library.graphics.finished)
        option("Smooth glass","Softens blocky reflections on car windows",\.smoothGlass,usual:store.library.graphics.finished)
        Heading("Screen effects","camera.filters")
        option("Background blur","The soft background in cutscenes and when you aim",\.screenBlur)
        option("Dark corners","The darker edges the game draws around the picture",\.darkCorners)
        option("Heat haze","The shimmer over hot roads",\.heatHaze)
        option("Motion blur","Smears fast movement. Off is clearer while frames are generated",\.motionBlur,usual:false)
        option("Darker while aiming","Darkens the picture when you aim or move fast",\.aimShade,usual:false)
    }
    @ViewBuilder private var picture:some View {
        let largeOutput = store.modernEngine && store.game?.linked != true && Graphics.supportsLargeOutput
        let config = largeOutput ? store.library.graphics : store.library.graphics.standardOutput
        let base = store.profile(config.base)
        Heading("Picture","sparkles.tv")
        Row(title:"Resolution",detail:!Graphics.supportsLargeOutput ? "1440p and 4K need 24 GB of memory and an M3 Pro or better"
                : config.output.largeOutput ? "Runs the game with its largest picture. Needs more memory and runs warmer"
                : config.upscaler == nil ? "What MetalFX builds from each frame" : nil,
            reset:undo(config.output != base.output) { $0.show(base.output) }) {
            GlassPicker(Binding(get:{config.output},set:{ var next = config; next.show($0); store.library.graphics = next }),
                        Output.allCases.filter { largeOutput || !$0.largeOutput }.map { ($0,$0.name) })
        }
        if config.output.largeOutput {
            Row(title:"Upscaler mode",detail:"How large the game renders before the picture is enlarged",reset:undo(config.upscalerMode != nil) { $0.upscalerMode = nil }) {
                GlassPicker(choices:UpscalerMode.allCases.map { ($0,$0.name) },selected:Binding<UpscalerMode?>(get:{ config.scale == nil ? config.mode : nil },set:{
                    var next = config
                    next.scale = nil; next.upscalerMode = $0 == .balanced ? nil : $0
                    store.library.graphics = next
                }),height:26)
            }
        }
        Adjustment(name:"Render scale",detail:config.percent == config.most ? "The most the game can render":"Higher is sharper and slower",value:Binding(get:{config.percent},set:{store.library.graphics.scale=$0}),
                   range:33...config.most,step:config.most % 5 == 0 ? 5:1,reset:undo(config.percent != base.percent) { $0.scale = base.scale })
        Adjustment(name:"Sharpness",value:Binding(
            get:{store.game?.linked == true && config.sharpness == nil && config.base.id == 5 ? 50 : config.sharpen},
            set:{store.library.graphics.sharpness=$0}),range:0...100,step:5,reset:undo(config.sharpen != base.sharpen) { $0.sharpness = base.sharpness }).disabled(!config.base.temporal)
        Row(title:"Sharp full screen",detail:"Fits the picture to every pixel of your display",reset:undo(config.sharpScreen == false) { $0.sharpScreen = nil }) {
            Toggle(tr("Sharp full screen"),isOn:Binding(get:{config.sharpScreen != false},set:{store.library.graphics.sharpScreen = $0 ? nil : false}))
                .toggleStyle(.switch).disabled(!Graphics.modern)
        }
        if store.modernEngine && Graphics.modern && config.sharpScreen != false {
            Row(title:"Screen scaling",detail:config.enlarged.detail,reset:undo(config.scaling != nil) { $0.scaling = nil }) {
                GlassPicker(Binding(get:{config.enlarged},set:{store.library.graphics.scaling = $0 == .edge ? nil : $0}),Scaling.allCases.map { ($0,$0.name) })
            }
        }
        if config.base.temporal && !config.output.largeOutput {
            Row(title:"Upscaling quality",detail:"The sizes AMD names for FSR. The same as moving Render scale") {
                GlassPicker(choices:config.qualities.map { ($0.0,$0.1) },selected:Binding<Int?>(get:{ config.qualities.first { $0.0 == config.percent }?.0 },set:{ store.library.graphics.scale = $0 }),height:26)
            }
        }
        if store.modernEngine && store.game?.linked != true && (Self.brighter || config.hdr == true) {
            option("HDR","The game's own HDR picture. A MacBook Air shows it only while its screen is below full brightness",\.hdr,usual:false)
        }
        if store.hasFSR4 { option("FSR 4","AMD's upscaler in place of MetalFX. Steadier thin lines, and slower",\.fsr4,usual:false) }
    }
    /// A screen that can show more than plain white: always on a MacBook Pro, with room below full brightness on an Air.
    private static var brighter: Bool { NSScreen.screens.contains { $0.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 } }
    /// The only settings here that also change while the game runs.
    @ViewBuilder private var upscaling:some View {
        let config = store.library.graphics
        if store.modernEngine && config.base.temporal && !(config.fsr4 == true && store.hasFSR4) && store.game?.linked != true {
            Row(title:"Upscaler",detail:config.upscales.detail,reset:config.upscaler == nil ? nil : { store.library.graphics.upscaler = nil }) {
                GlassPicker(Binding(get:{config.upscales},set:{store.library.graphics.upscaler = $0 == .metalfx ? nil : $0}),Upscaler.allCases.map { ($0,$0.name) })
            }
            Row(title:"Extra sharpening",detail:store.tracking ? "This and the upscaler change at once, also while you play" : "AMD's CAS on the finished picture. Made frames get it too",
                reset:config.extraSharp == true ? { store.library.graphics.extraSharp = nil } : nil) {
                Toggle(tr("Extra sharpening"),isOn:Binding(get:{config.extraSharp == true},set:{store.library.graphics.extraSharp = $0 ? true : nil})).toggleStyle(.switch)
            }
            if config.upscales == .metalfx && config.extraSharp != true {
                Row(title:"Fine detail",detail:config.sharpen > 0 ? "Gives back the fine lines and textures MetalFX leaves soft" : "Needs a Sharpness above 0",reset:config.fineDetail == false ? { store.library.graphics.fineDetail = nil } : nil) {
                    Toggle(tr("Fine detail"),isOn:Binding(get:{config.details},set:{store.library.graphics.fineDetail = $0 ? nil : false})).toggleStyle(.switch).disabled(config.sharpen == 0)
                }
            }
        }
    }
    /// The sets for this kind of Mac, one click each.
    @ViewBuilder private var air:some View {
        if Graphics.easy && store.modernEngine {
            let now = store.library.graphics, fast = Graphics.air(fine:false), fine = Graphics.air(fine:true), forty = Graphics.forty, best = Graphics.best
            Row(title:"MacBook Air M5",detail:now == forty ? "Aims at 40 frames a second on screen, with fewer pictures to make than 60" : now == fast ? "The most real frames: the lightest world, and no effects" : now == fine ? "A finer picture in a light world. A little slower and warmer" : now == best ? "The finest picture and a longer view, at 40 frames a second on screen. The warmest of the four" : "Four sets made for a Mac without a fan") {
                GlassPicker(choices:[(0,"Steady 40"),(1,"Performance"),(2,"Quality"),(3,"Best picture")],selected:Binding<Int?>(get:{ now == forty ? 0 : now == fast ? 1 : now == fine ? 2 : now == best ? 3 : nil },set:{ store.library.graphics = $0 == 0 ? .forty : $0 == 3 ? .best : .air(fine:$0 == 2) }),height:26)
            }.disabled(store.locked || !store.canTune).padding(.top,8)
        }
    }
    @ViewBuilder private var light:some View {
        let config = store.library.graphics
        Heading("Ray tracing","sun.max.fill")
        Row(title:"Hardware ray tracing",detail:!Graphics.rays ? "Needs an M3 or newer" : Hardware.fanless ? "Real shade and reflected light. Slower and hotter: on a Mac without a fan, expect fewer real frames" : Hardware.memory < 24 ? "Real shade and reflected light. Slower, and it takes up to 256 MB more graphics memory" : "Real shade and reflected light. Slower",
            reset:undo(config.rayTracing == true) { $0.rayTracing = nil }) {
            Toggle(tr("Hardware ray tracing"),isOn:Binding(get:{config.traces},set:{store.library.graphics.rayTracing = $0 ? true : nil})).toggleStyle(.switch).disabled(!Graphics.rays)
        }
        if config.traces {
            Row(title:"Sharp ray tracing",detail:config.tracesSharp ? "In use. The first start makes new shaders once, which takes a while" : "Sets the sharpest render, 2x frames and a light world. The first start makes new shaders once") {
                Button(tr("Use These")) { store.library.graphics.traceSharp() }.glassButton().disabled(config.tracesSharp)
            }
        }
    }
    @ViewBuilder private var water:some View {
        let config = store.library.graphics
        Heading("Water","water.waves")
        Row(title:"Water detail",detail:["The game's own standard water","Larger waves and a finer surface","The most waves and the finest surface. Slowest near the sea"][config.waterLevel],
            reset:undo(config.water != nil) { $0.water = nil }) {
            GlassPicker(Binding(get:{config.waterLevel},set:{store.library.graphics.water = $0}),[(0,"Standard"),(1,"High"),(2,"Ultra")])
        }.disabled(!store.modernEngine)
    }
    @ViewBuilder private var world:some View {
        let config = store.library.graphics
        Heading("World","building.2.fill")
        Row(title:"World detail",detail:worldLevel.wrappedValue == nil ? "Your own mix" : "Sets the three below together",
            reset:undo(worldLevel.wrappedValue != 0) { $0.lightWorld = nil; $0.extraDetail = nil; $0.viewDistance = nil; $0.traffic = nil; $0.crowds = nil }) {
            GlassPicker(choices:[(1,"Light"),(0,"Standard"),(2,"Full")],selected:worldLevel,height:26).disabled(store.game?.linked == true)
        }
        if store.modernEngine {
            Adjustment(name:"View distance",detail:"How far away buildings and trees keep their detail",value:Binding(get:{config.viewPercent},set:{store.library.graphics.viewDistance=$0}),
                       range:20...150,step:5,reset:undo(config.viewDistance != nil) { $0.viewDistance = nil })
            Adjustment(name:"Traffic",value:Binding(get:{config.trafficPercent},set:{store.library.graphics.traffic=$0}),
                       range:0...150,step:5,reset:undo(config.traffic != nil) { $0.traffic = nil })
            Adjustment(name:"Crowds",value:Binding(get:{config.crowdPercent},set:{store.library.graphics.crowds=$0}),
                       range:0...150,step:5,reset:undo(config.crowds != nil) { $0.crowds = nil })
            option("Richer trees and grass","Fuller plants that cast softer shadows. Slower in parks and swamps",\.richPlants,usual:false)
            option("Richer light and surfaces","Longer shadows, better light and deeper brick and road. Slower everywhere",\.richLight,usual:false)
        }
    }
    @ViewBuilder private var motion:some View {
        let config = store.library.graphics
        let base = store.profile(config.base)
        Heading("Motion","forward.frame.fill")
        Row(title:"Frame rate",detail:config.tooHot ? "More than a Mac without a fan can hold. It gets hot and slows down. Auto stays smoother" : config.pacing == 0 && config.resolvedRate() != nil && store.modernEngine ? "Auto holds this Mac to \(config.resolvedRate()!) in the game world, so heat does not slow it down" : "The most frames the game renders each second",
            reset:undo(config.pacing != base.pacing) { $0.presentHz = base.presentHz }) {
            GlassPicker(Binding(get:{config.pacing},set:{store.library.graphics.presentHz = $0 == 0 ? nil : $0}),
                        [(0,"Auto")] + Graphics.rates.map { ($0,"\($0)") })
        }
        Row(title:"Frame generation",detail:!Graphics.modern ? "Needs macOS 26 or newer" : config.motion,
            reset:undo(config.frames != base.frames) { $0.generate(base.frames) }) {
            GlassPicker(Binding(get:{config.frames},set:{store.library.graphics.generate($0)}),[(1,"Off"),(2,"2x"),(3,"3x"),(4,"4x")])
                .disabled(!config.base.temporal || !Graphics.modern)
        }
        if store.modernEngine && Graphics.modern && config.fg {
            Row(title:"Quick response",detail:config.isQuick ? "Each real frame is shown at once, and the next pictures are predicted" : "Made frames sit between two real ones. Cleaner edges, but the controls lag by most of a frame",
                reset:undo(config.quickResponse != nil) { $0.quickResponse = nil }) {
                Toggle(tr("Quick response"),isOn:Binding(get:{config.isQuick},set:{ on in store.library.graphics.quickResponse = on == (config.frames > 2) ? nil : on })).toggleStyle(.switch).disabled(!config.canBeQuick)
            }
        }
        if store.modernEngine && Graphics.modern && config.frames == 4 {
            option("Fill the screen","Makes a frame for every refresh. Off shows fewer frames and responds a little quicker",\.fillScreen)
        }
        if store.modernEngine {
            let steady = store.library.options.steady
            Row(title:"Steady play",detail:steady.detail,reset:undo(store.library.options.steadiness != nil) { _ in store.library.options.steadiness = nil }) {
                GlassPicker(Binding(get:{steady},set:{store.library.options.steadiness = $0}),Steadiness.allCases.map { ($0,$0.name) })
            }
        }
        Row(title:"Long session",detail:"A lighter world, render and no picture fixes. Keeps more real frames once the Mac is warm",
            reset:undo(config.longSession) { $0.playLong(false) }) {
            Toggle(tr("Long session"),isOn:Binding(get:{store.library.graphics.longSession},set:{store.library.graphics.playLong($0)})).toggleStyle(.switch)
        }
        if store.modernEngine && Graphics.modern {
            Row(title:"How frames are made",detail:!FrameMethod.own ? "This Mac uses MetalFX. The other methods need an M5 or newer" : config.frames > 2 ? "3x and 4x always follow the game's own movement" : config.making.detail,
                reset:undo(config.method != nil) { $0.method = nil }) {
                GlassPicker(Binding(get:{FrameMethod.own ? config.making : .metalfx},set:{store.library.graphics.method = $0 == .flow ? nil : $0}),
                            FrameMethod.allCases.map { ($0,$0.name) })
                    .disabled(!FrameMethod.own || config.frames != 2)
            }
        }
    }
    @ViewBuilder private var window:some View {
        Heading("While you play","macwindow")
        // Not locked for Silvex's counter: it hides and shows while a game runs.
        Row(title:"Hide the overlay",detail:store.library.options.counter == .metal ? "Hides the overlay. Applies the next time you play with Metal HUD" : "Hides the overlay completely. Works while you play") {
            Toggle(tr("Hide the overlay"),isOn:Binding(get:{store.library.options.hidden == true},set:{store.library.options.hidden = $0 ? true : nil})).toggleStyle(.switch)
        }.disabled(store.game?.linked == true || store.library.options.counter == .off || (store.locked && store.library.options.counter == .metal))
        Group {
            if store.game?.supportsTuning != false {
                Row(title:"Full screen") { Toggle(tr("Full screen"),isOn:Binding(get:{store.library.options.fullscreen == true},set:{store.library.options.fullscreen=$0})).toggleStyle(.switch) }
            }
            Row(title:"Show frame rate",detail:store.library.options.counter.detail) {
                GlassPicker($store.library.options.counter,Counter.allCases.map { ($0,$0.name) })
            }
            Row(title:"Ask about open apps",detail:"Before you play, offers to quit apps that use a lot of memory") {
                Toggle(tr("Ask about open apps"),isOn:Binding(get:{store.library.options.appWarning != false},set:{store.library.options.appWarning = $0 ? nil : false})).toggleStyle(.switch)
            }
            if store.modernEngine {
                Row(title:"Picture on the Play page",detail:"A frame from your last session. It stays on this Mac") {
                    Toggle(tr("Picture on the Play page"),isOn:Binding(get:{store.library.hidesScene != true},set:{store.setScene(kept:$0)})).toggleStyle(.switch)
                }
                Row(title:"Display aspect / ultrawide",detail:"Use 16:10 on MacBook screens or 21:9 on ultrawide monitors") {
                    GlassPicker(Binding(
                        get:{ store.library.options.customOutput ?? "" },
                        set:{ store.library.options.customOutput = $0.isEmpty ? nil : $0 }
                    ),[("","16:9"),("1728x1080","16:10"),("2560x1080","2560×1080"),("3440x1440","3440×1440")])
                }
                Row(title:"Scenery flicker fix",detail:"Stops distant trees and buildings from blinking on M3/M4 Macs (may lower FPS)") {
                    Toggle(tr("Scenery flicker fix"),isOn:Binding(get:{store.library.options.flickerFix == true},set:{store.library.options.flickerFix = $0 ? true : nil})).toggleStyle(.switch)
                }
                Row(title:"Brighter shadows",detail:"Lifts very dark indoor and night shadows without changing highlights") {
                    Toggle(tr("Brighter shadows"),isOn:Binding(get:{store.library.options.brightShadows == true},set:{store.library.options.brightShadows = $0 ? true : nil})).toggleStyle(.switch)
                }
            }
        }.disabled(store.locked)
    }
    private var settings: some View {
        PageView(title:"Graphics",detail:"Changes apply the next time you play.",sticker:.display) {
            if store.game?.previous != nil { Button(tr("Restore Last Run")) { store.restoreProfile() }.glassButton().disabled(store.locked) }
            Button(tr("Benchmark")) { store.performanceOpen = true }.glassButton()
        } content: {
            GlassPicker($store.topicShown,GraphicsTopic.allCases.map { ($0,$0.rawValue) },height:32).padding(.top,14)
            switch store.topicShown {
            case .overview:
                VStack(alignment:.leading,spacing:10) {
                    SetCards(store:store)
                    Text(tr:!store.canTune && store.game != nil ? "This linked game uses its own presets." : why).font(.system(size:12)).foregroundStyle(Color.soft).padding(.leading,4)
                }.padding(.top,20)
                Inspector(config:store.library.graphics,modern:store.modernEngine).padding(.top,18)
                air
                Row(title:"Share settings",detail:"Your code is \(store.setupCode). Enter it in Silvex on another Mac for the same graphics",reset:store.canUndoShared && !store.locked ? { store.undoShared() } : nil) {
                    Button(tr(copied ? "Copied" : "Copy Code")) {
                        store.copySetup(); copied = true
                        DispatchQueue.main.asyncAfter(deadline:.now()+2) { copied = false }
                    }.glassButton()
                    Button(tr("Enter Code…")) { store.enterSetup() }.glassButton().disabled(store.locked)
                }.disabled(store.game != nil && !store.canTune).padding(.top,8)
            case .picture:
                Group { picture }.disabled(store.locked || !store.canTune)
                upscaling.disabled(!store.canTune || (store.locked && !store.tracking))
            case .light: Group { if store.modernEngine { light }; world; water; if store.modernEngine { fixes } }.disabled(store.locked || !store.canTune)
            case .motion: Group { motion }.disabled(store.locked || !store.canTune)
            case .more: window
            }
        }
    }
}

/// The sets side by side: what each is for, and what it draws.
struct SetCards: View {
    @ObservedObject var store:Store
    private static let use = [6:"No made frames, for the quickest response",7:"The smoothest choice, and the coolest",8:"A sharper picture. Runs hotter",9:"The largest picture, for a Mac with a fan",10:"For a Mac that runs out of memory",40:"Even motion on a Mac without a fan"]
    private func card(_ id:Int) -> some View {
        let on = store.picked == id, shape = RoundedRectangle(cornerRadius:14,style:.continuous)
        let config:Graphics = id == 0 ? .auto() : id == 40 ? .forty : store.profile(.find(id))
        let rate = config.resolvedRate() ?? 30
        return Button { store.pick(id) } label: {
            VStack(alignment:.leading,spacing:4) {
                HStack {
                    Text(tr:id == 0 ? "Automatic" : id == 40 ? "Steady 40" : Preset.find(id).name).font(.system(size:14,weight:.semibold)).lineLimit(1)
                    Spacer(minLength:6)
                    Image(systemName:on ? "checkmark.circle.fill":"circle").font(.system(size:16)).foregroundStyle(on ? Color.paper:Color.soft.opacity(0.5))
                }
                Text(tr:id == 0 ? "Silvex picks what suits this Mac" : Self.use[id] ?? Preset.find(id).hint).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength:0)
                Text(tr:id == 0 ? "Recommended" : config.output.name + " · " + "Up to \(config.holdsForty ? 40 : config.fg ? rate*config.frames : rate) FPS").font(.system(size:12,weight:.medium)).monospacedDigit().foregroundStyle(id == 0 ? Color.accentBlue:Color.paper.opacity(0.85))
            }.padding(14).frame(maxWidth:.infinity,alignment:.leading).frame(height:106)
                .background(on ? Color.paper.opacity(0.10):Color.well,in:shape).overlay(shape.strokeBorder(on ? Color.paper.opacity(0.85):.white.opacity(0.10),lineWidth:on ? 1.5:1)).contentShape(shape)
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected:[])
    }
    var body:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:3),spacing:10) { ForEach([0]+store.picks,id:\.self) { card($0) } }
            .disabled(store.locked || store.game?.supportsTuning == false).opacity(store.locked ? 0.5:1)
    }
}

/// How one frame reaches the display, drawn to scale from the settings below it.
struct Inspector: View {
    let config:Graphics
    let modern:Bool
    private var screen:CGSize {
        guard let screen = NSScreen.main else { return CGSize(width:2560,height:1600) }
        return CGSize(width:screen.frame.width*screen.backingScaleFactor,height:screen.frame.height*screen.backingScaleFactor)
    }
    private static func pixels(_ text:String) -> CGSize {
        let part = text.split(whereSeparator:{ !$0.isNumber }).compactMap { Double($0) }
        return part.count == 2 ? CGSize(width:part[0],height:part[1]) : CGSize(width:1920,height:1080)
    }
    private var sizes:some View {
        let small = Self.pixels(config.render), full = Self.pixels(config.output.dimensions)
        let fit = min(screen.width/full.width,screen.height/full.height)
        let last = CGSize(width:full.width*fit,height:full.height*fit)
        let unit = 236/max(last.width,1)
        func frame(_ size:CGSize,_ color:Color,_ line:CGFloat) -> some View {
            RoundedRectangle(cornerRadius:5,style:.continuous).strokeBorder(color,lineWidth:line).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:5,style:.continuous))
                .frame(width:size.width*unit,height:size.height*unit)
        }
        return HStack(spacing:22) {
            ZStack(alignment:.bottomLeading) {
                frame(last,Color.paper.opacity(0.35),1)
                frame(full,Color.accentBlue.opacity(0.75),1.5)
                frame(small,Color.signal,2).background(Color.signal.opacity(0.35),in:RoundedRectangle(cornerRadius:5,style:.continuous))
            }.accessibilityHidden(true)
            VStack(alignment:.leading,spacing:11) {
                legend(Color.signal,"Rendered by the game",config.render)
                legend(Color.accentBlue.opacity(0.75),config.upscaler == nil ? "Built by MetalFX" : "Upscaler",config.output.dimensions.replacingOccurrences(of:"x",with:" × "))
                legend(Color.paper.opacity(0.35),config.sharpScreen != false && Graphics.modern && modern ? "Sharpened for your display" : "Stretched by macOS","\(Int(last.width)) × \(Int(last.height))")
            }
        }
    }
    private func legend(_ color:Color,_ name:String,_ value:String) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:9) {
            RoundedRectangle(cornerRadius:3).fill(color).frame(width:10,height:10)
            VStack(alignment:.leading,spacing:1) {
                Text(tr:value).font(.system(size:14,weight:.semibold)).monospacedDigit()
                Text(tr:name).font(.system(size:11)).foregroundStyle(Color.soft)
            }
        }.accessibilityElement(children:.combine)
    }
    private var frames:some View {
        let rate = config.resolvedRate() ?? 30
        return VStack(alignment:.leading,spacing:9) {
            Text(tr:config.fg ? "Up to \(config.holdsForty ? 40 : rate*config.frames) FPS" : "Up to \(rate) FPS").font(.system(size:20,weight:.semibold)).monospacedDigit()
            HStack(spacing:4) {
                ForEach(0..<12,id:\.self) { i in
                    let real = i % max(1,config.frames) == 0
                    RoundedRectangle(cornerRadius:3).fill(real ? Color.signal:Color.accentBlue.opacity(0.28)).frame(width:11,height:30)
                }
            }.accessibilityHidden(true)
            Text(tr:config.fg ? "\(rate) rendered, the rest made by MetalFX" : "Every frame is rendered by the game").font(.system(size:11)).foregroundStyle(Color.soft).fixedSize(horizontal:false,vertical:true)
        }.frame(width:190,alignment:.leading)
    }
    var body:some View {
        HStack(spacing:24) {
            sizes
            Spacer(minLength:0)
            Rectangle().fill(Color.paper.opacity(0.12)).frame(width:1,height:110)
            frames
        }.padding(22).card(18)
    }
}
