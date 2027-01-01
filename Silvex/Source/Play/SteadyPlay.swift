// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// How far Silvex goes to keep a warm Mac at one speed while the game runs.
enum Steadiness: String, Codable, CaseIterable, Hashable {
    case off, balanced, coolest
    var name: String { switch self { case .off: "Off"; case .balanced: "Balanced"; case .coolest: "Coolest" } }
    var detail: String {
        switch self {
        case .off: "Nothing changes while you play"
        case .balanced: "Spares a Mac without a fan from the first minute, so it slows down less. Lighter when memory runs out"
        case .coolest: "The same with fewer made frames. A little quicker to respond, less smooth"
        }
    }
}

/// The last step to the screen: how the finished picture is enlarged to the display's own pixels.
/// Measured on a MacBook Air M5 with 48 made and 12 rendered frames a second at its own display: 71 ms of graphics time in
/// each second for MetalFX, 35 for Edge, 12 for Simple. Against a sharp original Edge came closest: 25.7 dB, 25.3 and 23.9.
enum Scaling: String, Codable, CaseIterable {
    case edge, metalfx, linear
    var name: String { switch self { case .edge: "Edge"; case .metalfx: "MetalFX"; case .linear: "Simple" } }
    var detail: String {
        switch self {
        case .edge: "Follows the edges in the picture. Half the graphics time of MetalFX"
        case .metalfx: "Apple's own. The most graphics time, on every frame you see"
        case .linear: "The least graphics time, and softer"
        }
    }
    fileprivate var cost: Int { switch self { case .linear: 0; case .edge: 1; case .metalfx: 2 } }
}

/// What builds the full picture from the smaller one the game renders. The engine reads a change within a second.
/// Measured on a MacBook Air M5, 864 × 486 to 1080p on a made-up scene, against the true picture, still and moving:
/// MetalFX 29.9 and 26.3 dB in 0.5 ms, FSR 3.1 24.9 and 23.6 in 1.7, FSR 1 22.4 and 22.7 in 0.6, Bicubic 22.8 and 23.1 in
/// 0.5, Bilinear 22.8 and 23.2 in 0.15.
enum Upscaler: String, Codable, CaseIterable {
    case metalfx, fsr3, fsr1, bicubic, bilinear
    var name: String { switch self { case .metalfx: "MetalFX"; case .fsr3: "FSR 3.1"; case .fsr1: "FSR 1"; case .bicubic: "Bicubic"; case .bilinear: "Bilinear" } }
    var detail: String {
        switch self {
        case .metalfx: "Apple's own, from several frames. The best picture in our test, and quick"
        case .fsr3: "AMD's, from several frames. Softer than MetalFX in our test, with more graphics time"
        case .fsr1: "AMD's, from one frame. Clean edges, but fine detail flickers"
        case .bicubic: "One frame, smoothly enlarged. Fine detail flickers"
        case .bilinear: "The least graphics time, and the softest picture"
        }
    }
}

/// Decides, from one reading a second, how much of the world to give up. The engine reads the answer from a small
/// file (SILVEX_LIVE) once a second, so nothing needs a restart. It only ever goes below the player's own settings,
/// and level 0 is exactly those. What it cannot change during play: render size, output size and picture fixes.
struct SteadyPlay: Equatable {
    struct World: Equatable { var view, traffic, crowds: Int }
    struct Reading {
        var real: Double
        var heat: ProcessInfo.ThermalState
        /// The percentage of memory macOS still counts as free, and whether it asks apps to give some back.
        var free: Int?
        var pressed = false
        /// The graphics time of one rendered frame in ms. It grows for the same scene when macOS takes power away.
        var gpuTime: Double?
        /// macOS's own level of thermal pressure, 0 to 4. It speaks earlier than `heat`, which has no step before "fair".
        var pressure = 0
    }
    let mode: Steadiness
    let own: World
    /// The frame limit the game started with, and whether 4x fills the screen.
    let limit: Int?
    let fills: Bool
    let scaling: Scaling
    private(set) var level = 0
    private(set) var memoryLow = false
    private(set) var heat = ProcessInfo.ThermalState.nominal
    private var recent = [Double](), times = [Double]()
    /// The lowest graphics time of a frame seen at this level: what the Mac could do there.
    private var best: Double?
    private var sinceChange = 0, calm = 0, patience = 120
    /// The first speed after the last step, until it is known what that step did.
    private var judging = false
    private var first: Double?
    /// The heat at which a step brought nothing. Only a hotter Mac gets another one for heat.
    private var stuck: Warmth?
    private struct Warmth: Equatable { var heat, pressure: Int }

    init(mode: Steadiness, own: World, limit: Int?, fills: Bool, fanless: Bool, scaling: Scaling = .metalfx) {
        self.mode = mode; self.own = own; self.limit = limit; self.fills = fills; self.scaling = scaling
        least = mode != .off && fanless ? 1 : 0
        level = least
    }

    private struct Step { let world: World; let scaling: Scaling; let made: Int }
    private static let steps = [
        Step(world:World(view:35,traffic:15,crowds:15),scaling:.edge,made:4),
        Step(world:World(view:30,traffic:10,crowds:10),scaling:.linear,made:4),
        Step(world:World(view:25,traffic:5,crowds:5),scaling:.linear,made:3),
        Step(world:World(view:20,traffic:0,crowds:5),scaling:.linear,made:3)
    ]
    static let highest = steps.count
    /// Without a fan the heat of the first minute is what all later ones pay for, so level 1 is the start there.
    /// Measured on a MacBook Air M5 from a cool start, 4 minutes each: a limit of 15 gave 15 rendered frames a second,
    /// then 7 to 8 from the second minute on; level 1's world and limit gave 12, then 9 to 10. A limit of 10 was no better,
    /// so no level goes below 12.
    private let least: Int
    private var step: Step? { level > 0 ? Self.steps[level-1] : nil }
    /// Level 0 is the player's own. Each next one is lighter, and none is ever heavier than theirs.
    var world: World {
        guard let step = step?.world else { return own }
        return World(view:min(own.view,step.view),traffic:min(own.traffic,step.traffic),crowds:min(own.crowds,step.crowds))
    }
    /// Only where 4x fills the screen: five pictures for each of 12 frames are 60 a second. At 2x it would show 24.
    var rate: Int? { level > 0 && fills ? min(limit ?? 12,12) : nil }
    /// The most pictures for one real frame, the real one among them. None: as many as the screen has room for.
    var made: Int? {
        // Balanced never touches them. A test that cut them to four on a warm Mac took the screen from 58 to 35 pictures
        // a second for one more rendered frame, and the player saw it at once as lag.
        guard mode == .coolest, fills else { return nil }
        return step?.made
    }
    /// A cheaper last step to the screen. None: as the game was started.
    var lighterScaling: Scaling? { step.flatMap { $0.scaling.cost < scaling.cost ? $0.scaling : nil } }

    /// Returns true when the file has to be written again.
    mutating func read(_ now: Reading) -> Bool {
        guard mode != .off else { return false }
        let written = file
        heat = now.heat
        // Two edges, so that memory near one of them does not switch this on and off. 13 % is usual in the game.
        if now.pressed || (now.free.map { $0 < 7 } ?? false) { memoryLow = true }
        else if now.free.map({ $0 > 10 }) ?? true { memoryLow = false }
        sinceChange += 1
        if now.real > 0 {
            recent.append(now.real); if recent.count > 15 { recent.removeFirst() }
            if let ms = now.gpuTime, ms > 0 { times.append(ms); if times.count > 15 { times.removeFirst() } }
        }
        guard recent.count == 15 else { return file != written }
        let mean = recent.reduce(0,+) / 15, goal = Double(rate ?? limit ?? 30)
        let slower: Double? = times.count == 15 ? times.reduce(0,+) / 15 : nil
        if let slower { best = min(best ?? slower,slower) }
        let hot = now.heat != .nominal || now.pressure > 0
        if !hot { stuck = nil }
        // A minute after a step for heat: when the speed neither rose nor fell, the step changed nothing. The next one would
        // empty the world for no gain, so none follows at this heat. When the speed still falls, one does.
        if judging, first == nil { first = mean }
        if judging, let was = first, sinceChange >= 60 {
            if (was*0.92...was*1.03).contains(mean) { stuck = Warmth(heat:now.heat.rawValue,pressure:now.pressure) }
            judging = false; first = nil
        }
        // Early: the Mac is warm, falls behind, and each frame takes the graphics chip longer than it did at this level.
        // Late: it is much too slow already, whatever the reason.
        let losing = mean < goal * 0.9 && (slower.flatMap { ms in best.map { ms > $0 * 1.15 } } ?? false)
        let lost = mean < goal * 0.6
        let hotter = stuck.map { now.heat.rawValue > $0.heat || now.pressure > $0.pressure } ?? true
        // React promptly to active macOS memory pressure on 16 GB Macs instead of waiting a full minute while swapping.
        // Severe pressure (active Jetsam warning + <5% free) steps down in 10 s; normal low memory waits 35 s to avoid double-stepping in one burst.
        let severeMem = now.pressed && (now.free.map { $0 < 5 } ?? false)
        let memWait = severeMem ? 10 : 35
        // One step lighter, then time to see what it did. Memory pressure steps down quickly to prevent swap lockups.
        if level < Self.highest, (memoryLow && sinceChange >= memWait) || (sinceChange >= 25 && hot && !judging && hotter && (lost || losing)) {
            let forHeat = !memoryLow
            change(to:level + 1)
            judging = forHeat
            patience = min(960,patience * 2)
        } else if level > least, !memoryLow, mean > goal * (hot ? 0.75 : 0.6), !(hot && level == 1) {
            // Good minutes give one step back, never one good moment, and more of them each time it had to step in.
            // The player's own settings only come back on a cool Mac: they are what made it slow.
            calm += 1
            if calm >= patience { change(to:level - 1) }
        } else { calm = 0 }
        return file != written
    }
    private mutating func change(to next: Int) {
        level = next; sinceChange = 0; calm = 0; recent = []; times = []; best = nil; judging = false; first = nil
    }

    /// The few words the counter in the game has room for.
    var note: String {
        guard mode != .off else { return "" }
        let state = memoryLow ? "Memory low" : heat == .nominal ? "Cool" : heat == .fair ? "Warm" : "Hot"
        return state + (level > 0 ? "  Saver \(level)" : "")
    }
    /// What the engine reads. A line that is not there means: as the game was started.
    var file: String {
        guard mode != .off else { return "" }
        var lines = [String]()
        func part(_ percent: Int) -> String { String(format:"%.2f",locale:Locale(identifier:"en_US_POSIX"),Double(percent)/100) }
        if world != own { lines += ["draw=" + part(max(20,world.view)),"traffic=" + part(world.traffic),"crowd=" + part(world.crowds)] }
        if let rate, rate != limit { lines.append("rate=\(rate)") }
        if let made { lines.append("made=\(made)") }
        if let lighterScaling { lines.append("filter=\(lighterScaling.rawValue)") }
        return (lines + ["note=" + note]).joined(separator:"\n") + "\n"
    }
    /// For the log: what changed, in words.
    var story: String {
        level == 0 ? "your own settings" : "level \(level), view \(world.view) %, traffic \(world.traffic) %, crowds \(world.crowds) %"
            + (rate.map { ", limit \($0)" } ?? "") + (made.map { ", up to \($0)x" } ?? "") + (lighterScaling.map { ", \($0.rawValue) scaling" } ?? "")
    }
}
