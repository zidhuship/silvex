// SPDX-License-Identifier: GPL-3.0-or-later
import Carbon
import Foundation
import IOKit
import IOKit.hid
import Metal

enum Output: Int, Codable, CaseIterable {
    case hd = 720, plus = 936, full = 1080, qhd = 1440, uhd = 2160
    var width: Int { rawValue * 16 / 9 }
    var dimensions: String { "\(width)x\(rawValue)" }
    var name: String { self == .uhd ? "4K" : "\(rawValue)p" }
    /// Past 1080p the game runs in its larger profile, which sets more memory aside for its pictures.
    var largeOutput: Bool { self == .qhd || self == .uhd }
    var lower: Output { Self.allCases.last { $0.rawValue < rawValue } ?? self }
}

/// How large the game renders at 1440p and 4K, unless Render scale says otherwise.
enum UpscalerMode: String, Codable, CaseIterable {
    case quality, balanced, performance
    var name: String {
        switch self {
        case .performance: return "Performance"
        case .balanced: return "Balanced"
        case .quality: return "Quality"
        }
    }
    var scalePercent: Int {
        switch self {
        case .performance: return 50
        case .balanced: return 58
        case .quality: return 67
        }
    }
}

/// How the frame between two rendered ones is made.
enum FrameMethod: String, Codable, CaseIterable {
    case flow, fast, motion, metalfx
    var name: String { ["Smart","Fast","Motion","MetalFX"][Self.allCases.firstIndex(of:self)!] }
    var detail: String {
        switch self {
        case .flow: return "Checks every movement against both frames. The cleanest picture"
        case .fast: return "Like Smart, with a quicker search. A little less exact on smoke and wires"
        case .motion: return "Moves the last frame along with the game. MetalFX takes over in hard spots"
        case .metalfx: return "Apple's own frame generation"
        }
    }
    /// Silvex's own methods need the GPU of an M5 or newer. Others always use MetalFX.
    static var own = MTLCreateSystemDefaultDevice()?.supportsFamily(.apple10) == true
}

struct Graphics: Codable, Equatable {
    var preset: Int
    var output: Output = .hd
    var scale: Int?
    var sharpness: Int?
    var generation: Bool?
    var extraDetail: Bool?
    var lightWorld: Bool?
    var presentHz: Int?
    // Frames shown for each rendered one while frame generation is on.
    var multiplier: Int?
    // MetalFX enlarges the finished picture to the screen's own pixels. On unless turned off.
    var sharpScreen: Bool?
    // 0 is the game's own standard water, 2 its most detailed. Nil is 0.
    var water: Int?
    // The player's own numbers in percent of what the game itself would do. Nil follows the world detail.
    var viewDistance: Int?
    var traffic: Int?
    var crowds: Int?
    // Nil is Silvex's choice: Smart where the GPU has it.
    var method: FrameMethod?
    // Fixes for the picture. They cost frames, so they are off unless turned on. A Mac without a fan has them on.
    var steadyEdges: Bool?
    var smoothLight: Bool?
    var smoothGlass: Bool?
    // The game's own screen effects. On unless turned off.
    var screenBlur: Bool?
    var darkCorners: Bool?
    var heatHaze: Bool?
    // The game's own quality levels above its standard ones. Off unless turned on.
    var richPlants: Bool?
    var richLight: Bool?
    // How the finished picture is enlarged to the display. Nil is Edge.
    var scaling: Scaling?
    var enlarged: Scaling { sharpScreen == false ? .linear : scaling ?? .edge }
    // FSR 4 in place of MetalFX's upscaler, where the player installed that part of the engine. Off unless turned on.
    var fsr4: Bool?
    // What builds the full picture from the rendered one. Nil is MetalFX.
    var upscaler: Upscaler?
    var upscales: Upscaler { upscaler ?? .metalfx }
    // How large the game renders at 1440p and 4K. Nil is Balanced.
    var upscalerMode: UpscalerMode?
    var mode: UpscalerMode { upscalerMode ?? .balanced }
    /// 1440p and 4K need an M3 Pro or better with 24 GB. The engine's large profile was measured on an M4 Max and an M5 Pro.
    static var supportsLargeOutput = Hardware.memory >= 24
        && ["Pro", "Max", "Ultra"].contains(where: Hardware.chip.contains)
        && (MTLCreateSystemDefaultDevice()?.supportsFamily(.apple9) == true)
    // AMD's CAS sharpening on the finished picture, before the made frames. Off unless turned on.
    var extraSharp: Bool?
    // The detail MetalFX leaves soft, given back after it in place of plain sharpening. On unless turned off.
    var fineDetail: Bool?
    var details: Bool { fineDetail != false && upscales == .metalfx && extraSharp != true && fsr4 != true && base.temporal && sharpen > 0 }
    // The game's own HDR picture, on a screen that shows more than white. Off unless turned on.
    var hdr: Bool?
    /// The share of the full height AMD's quality modes render. Ultra Performance is below what 3x and 4x need.
    var qualities: [(Int,String)] {
        [(min(most,66),"Quality"),(59,"Balanced"),(50,"Performance")] + (frames > 2 ? [] : [(33,"Ultra Performance")])
    }
    /// Both for the engine while the game runs. FSR 4 is a part of its own, which has no such choice.
    var live: String { fsr4 == true ? "" : "up=\(upscales.rawValue)\ncas=\(extraSharp == true ? 1 : 0)\ndetail=\(fineDetail == false ? 0 : 1)\n" }
    // Hardware ray tracing in place of the engine's estimated light. Off unless turned on.
    var rayTracing: Bool?
    // Blur in motion, and the darker picture while aiming. Off unless turned on.
    var motionBlur: Bool?
    var aimShade: Bool?
    /// The GPU has ray tracing hardware: M3 and newer.
    static var rays = MTLCreateSystemDefaultDevice().map { $0.supportsRaytracing && $0.supportsFamily(.apple9) } ?? false
    var traces: Bool { Self.rays && rayTracing == true }
    /// The settings that go best with ray tracing: the largest render, two frames for each, and none of the fixes and
    /// effects that soften the picture. Reported from an M5 MacBook Pro with 16 GB: 43 to 45 frames shown.
    var tracesSharp: Bool { var best = self; best.traceSharp(); return traces && best == self }
    mutating func traceSharp() {
        rayTracing = true
        scale = most; sharpness = 58
        generate(2); presentHz = nil; method = nil
        lightWorld = true; extraDetail = nil; viewDistance = nil; traffic = nil; crowds = nil
        steadyEdges = true; smoothLight = false; smoothGlass = false
        screenBlur = false; heatHaze = false; darkCorners = false
        motionBlur = nil; aimShade = nil
    }
    // 4x makes a frame for every refresh of the screen. On unless turned off.
    var fillScreen: Bool?
    var fills: Bool { fg && frames == 4 && fillScreen != false }
    // Forty frames shown a second in place of one for each refresh: as many made ones as that takes. Off unless turned on.
    var steadyForty: Bool?
    var holdsForty: Bool { fills && steadyForty == true }
    // Made frames after the newest real one in place of between two: the real one waits for nothing. On with 3x and 4x unless
    // turned off. Off with 2x unless turned on: MetalFX makes its one frame between two real ones, with cleaner edges.
    var quickResponse: Bool?
    var canBeQuick: Bool { fg && (frames < 4 || fillScreen != false) }
    var isQuick: Bool { canBeQuick && (quickResponse ?? (frames > 2)) }
    /// The lighter set for playing long on a warm Mac. Measured on a hot MacBook Air M5 at 4x, against Smooth 1080:
    /// 9.5 rendered frames a second in place of 8.3, about 20 % less graphics energy for each, 54 on screen.
    var longSession: Bool {
        percent == min(most,45) && viewPercent == 35 && trafficPercent == 15 && crowdPercent == 15 && !edges && !light && !glass
    }
    mutating func playLong(_ on:Bool) {
        scale = on ? 45 : nil
        viewDistance = on ? 35 : nil; traffic = on ? 15 : nil; crowds = on ? 15 : nil
        if on { lightWorld = nil; extraDetail = nil }
        steadyEdges = on ? false : nil; smoothLight = on ? false : nil; smoothGlass = on ? false : nil
    }
    /// Two sets for a MacBook Air M5. Performance gives up more of the world and every effect than Long session does. Quality
    /// keeps that lighter world, which is what the processor and the heat depend on, and renders a finer picture in it.
    static func air(fine: Bool) -> Self {
        var g = Graphics(preset:7)
        g.playLong(true)
        g.generate(4)
        g.screenBlur = false; g.heatHaze = false
        if fine { g.scale = 58; g.sharpness = 35; g.steadyEdges = true }
        else { g.sharpness = 30; g.darkCorners = false; g.viewDistance = 30; g.traffic = 10; g.crowds = 10 }
        return g
    }
    /// The best picture a MacBook Air M5 makes at 40 shown a second. The processor holds each frame back there (105 ms a frame,
    /// 48 of them graphics, at 864 × 480), so the finest render costs less than it looks: two thirds of 1080p, the size FSR and
    /// MetalFX call Quality. A longer view than Steady 40, all the fixes for edges and light, and no effect that softens.
    static var best: Self {
        var g = air(fine:true)
        g.scale = 66; g.sharpness = 25; g.viewDistance = 50
        g.smoothLight = true; g.steadyForty = true
        return g
    }
    /// What Automatic picks on a MacBook Air M5, and on no other Mac: the set its maker plays with, code 5G10H8DT418SKA5PY1M.
    static var home: Self {
        var g = Graphics(preset:7,output:.hd,scale:50,sharpness:58,generation:true,multiplier:2,water:0)
        g.screenBlur = false; g.darkCorners = false; g.richPlants = true; g.richLight = true
        return g
    }
    static var airM5 = Hardware.fanless && Hardware.chip.hasSuffix(" M5")
    /// Silvex's choice for this Mac. A game linked from another folder has an engine of its own, which may not know all of the set.
    static func chosen(linked: Bool = false) -> Self {
        let choice = auto()
        return airM5 && choice.preset == 7 && !linked ? home : refined(choice.base,linked:linked)
    }
    /// The name of the set, or of the preset it started from.
    var title: String { self == .forty ? "Steady 40" : self == .best ? "Best picture" : Self.airM5 && self == .home ? "MacBook Air M5" : base.name }
    /// What the set was in earlier builds of 2.4.0.
    static var earlierForty: [Self] { var g = air(fine:false); g.steadyForty = true; return [g] }
    /// Forty shown a second, the lightest world to have the most real frames under them, and a third fewer pictures to make
    /// and to scale than for 60. Measured on a warm MacBook Air M5: 42 to 45 on screen from 9 to 11 real ones at 864 × 480, which
    /// looked blocky in motion. Half of 1080p with softer sharpening is a small step up from there.
    static var forty: Self {
        var g = air(fine:true)
        g.viewDistance = 30; g.traffic = 10; g.crowds = 10
        g.scale = 50; g.sharpness = 20; g.darkCorners = false
        g.steadyForty = true
        return g
    }
    /// A method from a shared code or another Mac stays saved, but only a Mac that has it uses it.
    var making: FrameMethod { FrameMethod.own ? method ?? .flow : .metalfx }
    /// An M5 without a fan holds about 12 rendered frames once it is warm. Four frames shown for each look smoother there
    /// than two, and a limit of 15 fills a 60 Hz screen exactly and leaves the sound its time.
    static var easy = Hardware.fanless && FrameMethod.own
    var usualFrames: Int { Self.easy ? 4 : 2 }
    var finished: Bool { Self.easy && fg }
    var edges: Bool { steadyEdges ?? finished }
    var light: Bool { smoothLight ?? finished }
    var glass: Bool { smoothGlass ?? finished }
    var touched: Bool { method != nil || edges != finished || light != finished || glass != finished || [screenBlur,darkCorners,heatHaze].contains(false) || richPlants == true || richLight == true || fillScreen == false || scaling != nil || fsr4 == true || rayTracing == true || motionBlur == true || aimShade == true || steadyForty == true || quickResponse != nil || upscaler != nil || upscalerMode != nil || extraSharp == true || fineDetail == false || hdr == true }
    static let rates = [15,20,24,30,40,60]
    // The most frames the game renders each second. 0 leaves it to the preset.
    var pacing: Int { presentHz.flatMap { Self.rates.contains($0) ? $0 : nil } ?? 0 }
    var frames: Int { fg ? min(4,max(2, multiplier ?? usualFrames)) : 1 }
    /// A limit above what a Mac without a fan holds with generated frames. It renders all it can, gets hot within minutes,
    /// and macOS then takes most of its power away (measured: 13.7 W cool, 5.1 W hot).
    var tooHot: Bool { Self.easy && fg && pacing > (frames == 4 ? 15 : 20) }
    var motion: String {
        if holdsForty { return "Makes as many frames as 40 a second take" }
        guard pacing != 0 else { return frames == 1 ? "Only rendered frames" : "\(frames - 1) generated for each rendered frame" }
        return frames == 1 ? "Up to \(pacing) FPS" : "\(pacing) rendered, up to \(pacing * frames) FPS shown"
    }
    mutating func generate(_ count:Int) {
        generation = count > 1
        multiplier = count > 1 && count != usualFrames ? count : nil
        // Native 40's limit is for rendered frames only.
        if tooHot { presentHz = nil }
    }
    var base: Preset { .find(preset) }
    /// Balanced on a Mac without a fan. The CPU holds the frame back there, so a finer picture costs nothing measurable:
    /// 50 % with less sharpening keeps hair and leaves free of speckles.
    var finer: Bool { finished && base.id == 7 }
    var percent: Int { min(most, max(frames > 2 ? 45 : 33, scale ?? (output.largeOutput ? mode.scalePercent : finer ? 50 : base.scale))) }
    /// 3x and 4x need a picture of 43 % of the output's height or more, which 45 % is the first to reach at 1080p.
    /// The game stops itself at the start when the picture it renders does not fit the memory it sets aside.
    /// Measured: about 1280 × 720 fits in the standard profile, and 1184 × 672 with Ultra water. The large one: 2560 × 1440, the engine's own limit.
    var most: Int {
        switch output {
        case .uhd: return 66
        case .qhd: return 100
        case .full: return waterLevel == 2 ? 62 : 66
        case .plus: return waterLevel == 2 ? 71 : 76
        case .hd: return waterLevel == 2 ? 92 : 100
        }
    }
    var sharpen: Int { min(100,max(0, sharpness ?? (finer ? 20 : [4,7,10].contains(base.id) ? 35 : base.id == 5 ? 25 : base.id == 6 ? 40 : base.id >= 8 ? 30 : 0))) }
    var render: String {
        let pixels = { (n: Int) in min(n / 16, Int((Double(n * percent) / 1600).rounded())) * 16 }
        return "\(pixels(output.width)) × \(pixels(output.rawValue))"
    }
    static var modern: Bool {
        if #available(macOS 26, *) { return true }
        return false
    }
    var fg: Bool { Self.modern && base.temporal && (generation ?? (base.id != 6 && base.id != 10)) }
    var waterLevel: Int { min(2, max(0, water ?? 0)) }
    /// View distance, traffic and crowds, as the launcher sets them.
    private var world: (Int,Int,Int) {
        if lightWorld == true { return (40,20,20) }
        if extraDetail == true { return (100,50,50) }
        switch base.id {
        case 1,2,3: return (50,50,50)
        case 6: return (50,25,25)
        case 7: return (50,35,35)
        case 9: return (100,50,50)
        case 10: return (40,20,20)
        default: return (70,50,50)
        }
    }
    var viewPercent: Int { min(150,max(20,viewDistance ?? world.0)) }
    var trafficPercent: Int { min(150,max(0,traffic ?? world.1)) }
    var crowdPercent: Int { min(150,max(0,crowds ?? world.2)) }
    /// The rate the launcher settles on when the frame rate is on Auto. Nil is the game's own 30.
    func resolvedRate(fanless: Bool = Hardware.fanless) -> Int? { pacing != 0 ? pacing : base.id == 10 ? 30 : fg && fanless ? (frames == 4 ? 15 : 20) : nil }
    var custom: Bool { output != (base.full ? .full : .hd) || scale != nil || sharpness != nil || generation != nil || multiplier != nil || extraDetail == true || lightWorld == true || pacing != 0 || sharpScreen == false || water != nil || viewDistance != nil || traffic != nil || crowds != nil || touched }
    static func auto(chip: String = Hardware.chip, memory: Int = Hardware.memory, modern: Bool = modern) -> Self {
        let id = Preset.recommend(chip:chip, memory:memory, modern:modern)
        return Graphics(preset:id)
    }
    /// A render scale chosen for 1080p says nothing about 4K, and the other way round.
    mutating func show(_ size: Output) {
        if size.largeOutput != output.largeOutput { scale = nil; upscalerMode = nil }
        output = size
    }
    /// The same settings where 1440p and 4K cannot run: 1080p in their place.
    var standardOutput: Graphics {
        guard output.largeOutput else { return self }
        var g = self
        g.output = .full; g.upscalerMode = nil
        return g
    }
    var environment: [String:String] {
        // The saved choice may come from another Mac.
        if output.largeOutput && !Self.supportsLargeOutput { return standardOutput.environment }
        var env = ["SILVEX_OUTPUT":output.dimensions, "SILVEX_FG":fg ? "1":"0"]
        if output.largeOutput {
            env["SILVEX_UPSCALER_MODE"] = mode.rawValue
            if scale != nil { env["SILVEX_SCALE"] = String(percent) }
        } else {
            env["SILVEX_SCALE"] = String(percent)
        }
        if fg { env["SILVEX_FG_MULTIPLIER"] = String(frames) }
        if fg && frames == 4 && fillScreen == false { env["SVX_METALFX_FG_FILL"] = "0" }
        if holdsForty { env["SVX_FG_TARGET"] = "40" }
        if isQuick { env["SVX_FG_AHEAD"] = "1" }
        if fg, method != nil { env["SILVEX_FG_METHOD"] = making.rawValue }
        for (name,on) in [("STEADY_EDGES",edges),("SMOOTH_LIGHT",light),("SMOOTH_GLASS",glass)] where on {
            env["SILVEX_\(name)"] = "1"
        }
        for (name,on) in [("SCREEN_BLUR",screenBlur),("DARK_CORNERS",darkCorners),("HEAT_HAZE",heatHaze)] where on == false {
            env["SILVEX_\(name)"] = "0"
        }
        if let scaling, sharpScreen != false { env["SILVEX_SCALING"] = scaling.rawValue }
        if fsr4 == true { env["SILVEX_FSR4"] = "1" }
        else {
            if let upscaler { env["SILVEX_UPSCALER"] = upscaler.rawValue }
            if extraSharp == true { env["SILVEX_CAS"] = "1" }
            if fineDetail == false { env["SILVEX_FINE_DETAIL"] = "0" }
        }
        if hdr == true { env["SILVEX_HDR"] = "1" }
        if traces { env["SILVEX_RAYS"] = "1" }
        if motionBlur == true { env["SILVEX_MOTION_BLUR"] = "1" }
        if aimShade == true { env["SILVEX_AIM_SHADE"] = "1" }
        if richPlants == true { env["SILVEX_PLANTS"] = "1" }
        if richLight == true { env["SILVEX_LIGHTING"] = "1" }
        if extraDetail == true { env["SILVEX_DETAIL"] = "1" }
        if sharpScreen == false { env["SILVEX_SCREEN_SCALE"] = "0" }
        if water != nil { env["SILVEX_WATER"] = String(waterLevel) }
        if viewDistance != nil { env["SILVEX_DRAW"] = String(viewPercent) }
        if traffic != nil { env["SILVEX_TRAFFIC"] = String(trafficPercent) }
        if crowds != nil { env["SILVEX_CROWD"] = String(crowdPercent) }
        if base.temporal && sharpness != nil { env["SILVEX_SHARP"] = String(sharpen) }
        return env
    }
    var lighter: Self {
        var result = self
        if extraDetail == true { result.extraDetail = false }
        else if percent > 60 { result.scale = max(60,percent-10) }
        else if output != .hd { result.output = output.lower }
        else if percent > 55 { result.scale = max(55,percent-5) }
        return result
    }
}

extension Graphics {
    init(preset: Int) { self.init(preset:preset, output:Preset.find(preset).full ? .full : .hd) }
}

/// Where the letters are on the player's keyboard. The game's keys follow their place: WASD is ZQSD on AZERTY.
enum KeyLayout: String, Codable, CaseIterable {
    case automatic, qwerty, azerty, qwertz, colemak
    static let us = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    var name: String { self == .automatic ? "Automatic" : rawValue == "colemak" ? "Colemak" : rawValue.uppercased() }
    /// The letter this layout has where a US keyboard has A to Z.
    var letters: String {
        switch self {
        case .automatic: return Self.ofThisMac
        case .qwerty: return Self.us
        case .azerty: return "QBCDEFGHIJKLMNOPARSTUVZXYW"
        case .qwertz: return "ABCDEFGHIJKLMNOPQRSTUVWXZY"
        case .colemak: return "ABCSFTDHUNEIMKYOQPRGLVWXJZ"
        }
    }
    /// Each letter once. A place without a letter gets one that is left. Without letters under WASD nothing moves.
    static func complete(_ found:[Character?]) -> String {
        guard found.count == 26 else { return us }
        var result = [Character?](repeating:nil,count:26), left = Array(us)
        for (i,letter) in found.enumerated() { if let letter, let at = left.firstIndex(of:letter) { result[i] = letter; left.remove(at:at) } }
        for key in "WASD" where result[Int(key.asciiValue!)-65] == nil { return us }
        // Its own letter first, so M stays M on AZERTY.
        for (i,letter) in us.enumerated() where result[i] == nil { if let at = left.firstIndex(of:letter) { result[i] = letter; left.remove(at:at) } }
        for i in result.indices where result[i] == nil { result[i] = left.removeFirst() }
        return String(result.map { $0! })
    }
    /// The Mac's key codes of the places of A to Z on a US keyboard.
    static let places:[UInt16] = [0,11,8,2,14,3,5,4,34,38,40,37,46,45,31,35,12,15,1,17,32,9,13,7,16,6]
    static var ofThisMac: String {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source,kTISPropertyUnicodeKeyLayoutData) else { return us }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return letters(in:data)
    }
    static func letters(in data:Data) -> String {
        let found:[Character?] = data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to:UCKeyboardLayout.self).baseAddress else { return [] }
            return places.map { place in
                var dead:UInt32 = 0, count = 0, text = [UniChar](repeating:0,count:4)
                guard UCKeyTranslate(layout,place,UInt16(kUCKeyActionDown),0,UInt32(LMGetKbdType()),OptionBits(kUCKeyTranslateNoDeadKeysMask),&dead,4,&count,&text) == noErr, count == 1,
                      let letter = String(utf16CodeUnits:text,count:1).uppercased().first, us.contains(letter) else { return nil }
                return letter
            }
        }
        // A keyboard without Latin letters: Windows programs get the US ones.
        return found.contains { $0 != nil } ? complete(found) : us
    }
    /// The keys of a list such as "W A S D" or "Ctrl, Q" on a keyboard with these letters.
    static func shown(_ keys:String,on letters:String) -> String {
        let to = Array(letters)
        return keys.components(separatedBy:" ").map { word in
            let key = word.hasSuffix(",") ? String(word.dropLast()) : word
            guard key.count == 1, let at = key.first?.asciiValue, (65...90).contains(at), to.count == 26 else { return word }
            return String(to[Int(at)-65]) + (word.hasSuffix(",") ? "," : "")
        }.joined(separator:" ")
    }
}

struct InputSettings: Codable {
    static let keyboard = "WASDFGHQEUOVRCPIJKLBXY"
    static let pad = "ABXYLR"
    var keys = keyboard
    var buttons = pad
    var enabled = true
    var unified = false
    var rumble = false
    var layout: KeyLayout? // Nil follows the Mac's keyboard.
    var ownKeys: [String:String]? // The player's keys while a ready-made layout is chosen.
    var prompts: String? // Which buttons the game draws. Nil follows the device used last.
    static let pictures = [("auto","Automatic"),("xbox","A B X Y"),("playstation","PlayStation"),("keyboard","Keyboard")]
    var picture: String { enabled ? Self.pictures.first { $0.0 == prompts }?.0 ?? "auto" : "keyboard" }
    // I J K L move the camera as the right stick does. An engine that does not take them beside the mouse then flies planes with these keys, not the mouse. Nil is off.
    var lookKeys: Bool?
    var zone = 15
    var gain = 100
    var sound = false // Kept to read 2.x libraries. The launcher always prioritizes audio.
    // Unified engine controller & compatibility settings (all optional for backward-compatible Library.json).
    var compatMode: Bool?          // Forces SDL_JOYSTICK_HIDAPI=0 when a pad misbehaves
    var backgroundInput: Bool?     // Keeps controller input active when unfocused
    var nintendoLabels: Bool?      // Uses printed Nintendo A/B & X/Y labels instead of positional ABXY
    var hideDuplicateXInput: Bool? // Suppresses duplicate 0x05AC/0x0004 virtual XInput pad
    var sdlReportMs: Int?          // Analog stick report coalescing interval in ms (0..16, default 4)
    var ngxSigner: Bool?           // Enables NGX signature redirect for DLSS->MetalFX
    var hideWineExports: Bool?     // Hides ntdll wine_* exports when a game disables features under Wine
    static func validated(_ value:String, _ alphabet:String) -> String {
        value.utf8.count == alphabet.utf8.count && value.utf8.sorted() == alphabet.utf8.sorted() ? value : alphabet
    }
    static func swapping(_ mapping:String, in alphabet:String, index:Int, key:Character) -> String {
        var order = Array(validated(mapping, alphabet))
        if order.indices.contains(index), let other = order.firstIndex(of:key) { order.swapAt(index,other) }
        return String(order)
    }
    var environment: [String:String] {
        var env = [
            "SVX_PROMPTS":picture, "SILVEX_LAYOUT":(layout ?? .automatic).letters,
            "SVX_HOST_PADS":enabled ? "1":"0", "SVX_PAD_REARM":"1",
            "SVX_ONE_PAD":unified && enabled ? "1":"0", "SVX_PAD_RUMBLE":rumble && enabled ? "1":"0",
            "SVX_STICK_DEADZONE":String(Double(min(40,max(0,zone)))/100),
            "SILVEX_STICK":String(Double(min(200,max(50,gain)))/100),
            "SILVEX_KEYS":Self.validated(keys,Self.keyboard), "SILVEX_BUTTONS":Self.validated(buttons,Self.pad),
            "SVX_PAD_BACKGROUND":(backgroundInput ?? true) ? "1":"0",
            "SVX_DISABLE_HIDAPI":(compatMode == true) ? "1":"0",
            "SVX_NINTENDO_BUTTON_LABELS":(nintendoLabels == true) ? "1":"0",
            "SVX_HIDE_DUPLICATE_XINPUT":(hideDuplicateXInput == true) ? "1":"0",
            "SVX_SDL_REPORT_MS":String(min(16, max(0, sdlReportMs ?? 4)))
        ]
        if ngxSigner == false { env["SVX_NGX_SIGNER"] = "0" }
        if hideWineExports == false { env["SVX_HIDE_WINE_EXPORTS"] = "0" }
        if lookKeys == true { env["SILVEX_LOOK_KEYS"] = "1" }
        return env
    }
}

/// Hardware controller summary read from the macOS I/O Registry without opening any device
/// (zero Input Monitoring prompt).
struct DetectedPad: Equatable, Identifiable {
    enum Kind: String, Equatable {
        case steamPuck = "Steam Controller Puck"
        case steamController = "Steam Controller"
        case xboxUSBXInput = "Xbox USB XInput"
        case xbox = "Xbox"
        case playStation = "PlayStation"
        case nintendo = "Nintendo"
        case generic = "Controller"
    }
    enum Transport: String, Equatable {
        case usb = "USB"
        case bluetooth = "Bluetooth"
        case other = ""
    }
    let id: UInt64
    let name: String
    let vendor: Int
    let product: Int
    let kind: Kind
    let transport: Transport
    let usbXInput: Bool
    var battery: Int?

    var isValveSteamPad: Bool { kind == .steamPuck || kind == .steamController }
    var needsInputMonitoring: Bool { transport == .bluetooth && !usbXInput }

    static func classify(vendor: Int, product: Int, name: String, usbXInput: Bool) -> Kind {
        if usbXInput { return .xboxUSBXInput }
        if vendor == 0x28DE {
            if product == 0x1304 { return .steamPuck }
            if [0x1302, 0x1303, 0x1102, 0x1142].contains(product) { return .steamController }
        }
        if vendor == 0x054C { return .playStation }
        if vendor == 0x057E { return .nintendo }
        if vendor == 0x045E { return .xbox }
        let lower = name.lowercased()
        if lower.contains("dualsense") || lower.contains("dualshock") || lower.contains("ps4") || lower.contains("ps5") {
            return .playStation
        }
        if lower.contains("xbox") { return .xbox }
        if lower.contains("switch") || lower.contains("joy-con") || lower.contains("gamecube") { return .nintendo }
        if lower.contains("steam controller") { return .steamController }
        return .generic
    }

    static func isGamepadUsage(page: Int?, usage: Int?) -> Bool {
        page == 1 && [4, 5, 8].contains(usage ?? 0)
    }

    static func isUSBXInput(interfaceClass: Int?, subclass: Int?, protocol proto: Int?) -> Bool {
        interfaceClass == 0xFF && ((subclass == 0x5D && proto == 0x01) || (subclass == 0x47 && proto == 0xD0))
    }

    static func scanIOKit() -> [DetectedPad] {
        var found = [DetectedPad]()
        var seen = Set<UInt64>()
        func intProp(_ e: io_registry_entry_t, _ k: String) -> Int? {
            IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int
        }
        func strProp(_ e: io_registry_entry_t, _ k: String) -> String? {
            (IORegistryEntryCreateCFProperty(e, k as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String)
                .flatMap { $0.isEmpty ? nil : $0 }
        }
        func entryID(_ e: io_registry_entry_t) -> UInt64 {
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(e, &id)
            return id
        }
        func walk(_ cls: String, _ body: (io_service_t) -> Void) {
            var it: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(cls), &it) == KERN_SUCCESS else { return }
            defer { IOObjectRelease(it) }
            while case let svc = IOIteratorNext(it), svc != 0 {
                body(svc)
                IOObjectRelease(svc)
            }
        }
        walk("IOHIDDevice") { svc in
            let vid = intProp(svc, "VendorID") ?? 0
            let pid = intProp(svc, "ProductID") ?? 0
            let pairs = IORegistryEntryCreateCFProperty(svc, "DeviceUsagePairs" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [[String: Int]] ?? []
            let isSteam = vid == 0x28DE && [0x1302, 0x1303, 0x1304, 0x1102, 0x1142].contains(pid)
            let isPad = isSteam
                || isGamepadUsage(page: intProp(svc, "PrimaryUsagePage"), usage: intProp(svc, "PrimaryUsage"))
                || pairs.contains { isGamepadUsage(page: $0["DeviceUsagePage"], usage: $0["DeviceUsage"]) }
            guard isPad else { return }
            let id = entryID(svc)
            guard seen.insert(id).inserted else { return }
            let name = strProp(svc, "Product") ?? "Controller"
            let rawBus = (strProp(svc, "Transport") ?? "").lowercased()
            let transport: Transport = rawBus.hasPrefix("bluetooth") ? .bluetooth : rawBus == "usb" ? .usb : .other
            let kind = classify(vendor: vid, product: pid, name: name, usbXInput: false)
            found.append(DetectedPad(id: id, name: name, vendor: vid, product: pid, kind: kind, transport: transport, usbXInput: false))
        }
        walk("IOUSBHostInterface") { svc in
            guard isUSBXInput(interfaceClass: intProp(svc, "bInterfaceClass"),
                              subclass: intProp(svc, "bInterfaceSubClass"),
                              protocol: intProp(svc, "bInterfaceProtocol")) else { return }
            var parent: io_registry_entry_t = 0
            let hasParent = IORegistryEntryGetParentEntry(svc, kIOServicePlane, &parent) == KERN_SUCCESS && parent != 0
            defer { if hasParent { IOObjectRelease(parent) } }
            let src = hasParent ? parent : svc
            let id = entryID(src)
            guard seen.insert(id).inserted else { return }
            let vid = intProp(src, "idVendor") ?? 0
            let pid = intProp(src, "idProduct") ?? 0
            let name = strProp(src, "USB Product Name") ?? strProp(src, "kUSBProductString") ?? "Xbox USB Controller"
            found.append(DetectedPad(id: id, name: name, vendor: vid, product: pid, kind: .xboxUSBXInput, transport: .usb, usbXInput: true))
        }
        return found
    }

    static var inputMonitoringGranted: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }
}

extension Library {
    // 1.x stores a preset index. Keep it authoritative and retain its original 720p
    // defaults until the user actually chooses a new profile.
    var graphics: Graphics {
        get {
            if current == nil, let defaultGraphics, defaultGraphics.preset == preset.id { return defaultGraphics }
            if let saved = current?.graphics, saved.preset == preset.id { return saved }
            return Graphics(preset:preset.id)
        }
        set {
            let id = newValue.base.id
            // Choosing anything by hand ends the automatic choice.
            if current == nil { defaultPreset = id; defaultGraphics = newValue; defaultAutomatic = nil; return }
            edit { $0.preset = id; $0.graphics = newValue; $0.automatic = nil }
        }
    }
    var input: InputSettings {
        get { options.input ?? InputSettings() }
        set { options.input = newValue }
    }
    // Create exactly one private, byte-for-byte snapshot before the UI can write
    // the first v2 preference. Never overwrite corrupt or future-version data.
    static func openForUpgrade(at url:URL = file) throws -> Library {
        let fm = FileManager.default
        guard fm.fileExists(atPath:url.path) else {
            var fresh = Library()
            fresh.automatic = true
            return fresh
        }
        let raw = try Data(contentsOf:url)
        var value = try JSONDecoder().decode(Library.self,from:raw)
        guard (value.format ?? 1) <= 2 else { throw Problem("Use a newer version of Silvex to open this library.") }
        value.refreshAutomatic()
        // Steady 40 as it was chosen is Steady 40 as it is now. One the player changed stays theirs.
        for i in value.games.indices where value.games[i].graphics.map(Graphics.earlierForty.contains) == true { value.games[i].graphics = .forty }
        if value.format == nil {
            let dest = url.deletingLastPathComponent().appendingPathComponent("Library.before-2.0.json")
            if !fm.fileExists(atPath:dest.path) {
                try raw.write(to:dest,options:.withoutOverwriting)
                try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:dest.path)
            }
        }
        return value
    }
    mutating func relocate(_ selection:URL) throws {
        guard let game = current, !game.linked else { throw Problem("Linked games use their own location.") }
        let url = try GameFile.choose(selection).url
        guard url.lastPathComponent.caseInsensitiveCompare(URL(fileURLWithPath:game.path).lastPathComponent) == .orderedSame,
              !games.contains(where:{ $0.id != game.id && $0.path == url.path }) else {
            throw Problem("Select the same game executable at its new location.")
        }
        edit { $0.path = url.path }
    }
}

extension Library {
    /// Silvex picks the graphics for this Mac, and again if the library moves to another one.
    var automatic: Bool {
        get { (current == nil ? defaultAutomatic : current?.automatic) == true }
        set {
            graphics = newValue ? suggestedGraphics : graphics
            guard newValue else { return }
            if current == nil { defaultAutomatic = true } else { edit { $0.automatic = true } }
        }
    }
    mutating func refreshAutomatic() {
        if defaultAutomatic == true {
            let choice = Graphics.auto()
            defaultPreset = choice.preset
            defaultGraphics = Graphics.chosen()
        }
        let chosen = selected
        for id in games.filter({ $0.automatic == true }).map(\.id) {
            selected = id
            automatic = true
        }
        selected = chosen
    }
    var suggestedGraphics: Graphics {
        let choice = Graphics.auto()
        guard current?.supportsTuning != false else { return Graphics(preset:choice.preset) }
        var config = Graphics.chosen(linked:current?.linked == true)
        if choice.base.full { return config }
        if !engine.isEmpty && URL(fileURLWithPath:engine).standardizedFileURL.path != Installer.root.standardizedFileURL.path &&
            !FileManager.default.fileExists(atPath:engine+"/.silvex-timing") {
            config.presentHz = nil
        }
        return config
    }
    mutating func beginProfile() {
        let active = graphics
        edit { $0.pendingProfile = active; $0.pendingAutomatic = $0.automatic }
    }
    /// Back to what the last good run used. Automatic comes back only while it still means the same graphics: after an
    /// update it can mean others, and those may be the ones that did not work.
    mutating func restorePrevious() {
        guard let saved = current?.previous else { return }
        if current?.previousAutomatic == true, suggestedGraphics == saved { automatic = true } else { graphics = saved }
        edit { $0.pendingProfile = nil; $0.pendingAutomatic = nil }
    }
    mutating func endProfile(success:Bool) {
        edit {
            if success { $0.previous = $0.pendingProfile; $0.previousAutomatic = $0.pendingAutomatic }
            $0.pendingProfile = nil
            $0.pendingAutomatic = nil
        }
    }
}

extension SaveCopy {
    // Automatic copies are local and capped. Never delete an old save without asking.
    static let limit = 100
    /// The same files with the same contents.
    static func same(_ one: URL, _ two: URL) -> Bool {
        let fm = FileManager.default
        func files(_ root: URL) -> Set<String>? {
            guard let all = fm.enumerator(atPath:root.path) else { return nil }
            var names = Set<String>()
            while let name = all.nextObject() as? String {
                if all.fileAttributes?[.type] as? FileAttributeType != .typeDirectory { names.insert(name) }
            }
            return names
        }
        guard let first = files(one), first == files(two) else { return false }
        return first.allSatisfy { fm.contentsEqual(atPath:one.appendingPathComponent($0).path,andPath:two.appendingPathComponent($0).path) }
    }
    /// Nil when there is nothing to copy yet: a new game starts without saves.
    static func automatic(_ game:Game, source saves:URL? = nil, root:URL = Library.directory) throws -> URL? {
        let fm = FileManager.default
        let dir = root.appendingPathComponent("Backups/Autosaves/" + game.id.uuidString, isDirectory:true)
        guard saves != nil || !game.saves.isEmpty, dir.resolvingSymlinksInPath().path == dir.path else {
            throw Problem("Check your save and backup folders in Setup.")
        }
        let source = (saves ?? URL(fileURLWithPath:game.saves)).standardizedFileURL
        guard fm.fileExists(atPath:source.path) else { return nil }
        guard !dir.path.hasPrefix(source.path + "/"), dir.path != source.path else {
            throw Problem("Select a separate folder for your game saves.")
        }
        try fm.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let copies = try fm.contentsOfDirectory(atPath:dir.path).filter { $0.hasPrefix("Silvex ") }
        // Nothing changed since the newest copy: that one is enough. The date comes first in each name.
        if let newest = copies.max().map({ dir.appendingPathComponent($0) }), same(source,newest) { return newest }
        guard copies.count < limit else { throw Problem("100 automatic backups saved. Move older copies from Backups or switch off automatic backup in Setup.") }
        do { return try backup(from:source,into:dir) } catch is NothingToBackUp { return nil }
    }
}
