// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

extension PlayLog {
    /// Seconds played on each of the last days, today last.
    static func days(_ logs:[PlayLog],count:Int = 14,now:Date = Date(),calendar:Calendar = .current) -> [(day:Date,seconds:Double)] {
        let today = calendar.startOfDay(for:now)
        return (0..<count).reversed().compactMap { back in
            guard let day = calendar.date(byAdding:.day,value:-back,to:today) else { return nil }
            return (day,logs.filter { calendar.isDate($0.date,inSameDayAs:day) }.reduce(0) { $0+$1.seconds })
        }
    }
}

/// One thing a game needs, and the click that puts it right.
struct Check: Identifiable {
    enum Level { case good, note, bad }
    let id:String
    var level = Level.good
    let detail:String
    var fix:String? = nil
}

extension Check {
    static func game(chosen:Bool,found:Bool) -> Check {
        !chosen ? .init(id:"Game",level:.bad,detail:"Add a game you own",fix:"Add Game") :
            found ? .init(id:"Game",detail:"Found on this Mac") : .init(id:"Game",level:.bad,detail:"The game was moved or deleted",fix:"Locate…")
    }
    static func engine(missing:Bool,newer:Bool) -> Check {
        missing ? .init(id:"Engine",level:.bad,detail:"Not installed yet",fix:"Install") : newer ? .init(id:"Engine",level:.note,detail:"A newer one is ready",fix:"Update") : .init(id:"Engine",detail:"Installed")
    }
    /// `free` is macOS's own figure, in percent. Play asks about large apps by itself.
    static func memory(free:Int?) -> Check {
        guard let free else { return .init(id:"Memory",detail:"Enough free") }
        return free < 25 ? .init(id:"Memory",level:.note,detail:"Low. Close apps you do not need") : .init(id:"Memory",detail:"Enough free")
    }
    static func space(free:Int64?) -> Check {
        guard let free else { return .init(id:"Disk space",detail:"Space unknown") }
        let text = ByteCountFormatter.string(fromByteCount:free,countStyle:.file) + " free"
        return free < 10_000_000_000 ? .init(id:"Disk space",level:.note,detail:text,fix:"Free Up…") : .init(id:"Disk space",detail:text)
    }
    static func shaders(saved:Int) -> Check {
        saved > 0 ? .init(id:"Shaders",detail:"\(saved.formatted()) saved") : .init(id:"Shaders",level:.note,detail:"The first start is slow, once")
    }
    static func saves(kept:Bool) -> Check { .init(id:"Saves",detail:kept ? "Kept by Silvex" : "None yet") }
    static func drive(isInternal:Bool?) -> Check {
        isInternal == false
            ? .init(id:"Storage",level:.note,detail:"External drive · Internal SSD or fast NVMe recommended")
            : .init(id:"Storage",detail:"Internal SSD")
    }
}

extension Store {
    func readiness() -> [Check] {
        if isPreview {
            return [.game(chosen:game != nil,found:true),.engine(missing:needsEngine,newer:false),.memory(free:61),.space(free:212_000_000_000),.shaders(saved:cache?.files ?? 0),.saves(kept:game != nil)]
        }
        let free = (try? FileManager.default.homeDirectoryForCurrentUser.resourceValues(forKeys:[.volumeAvailableCapacityKey]))?.volumeAvailableCapacity
        let isInternal: Bool? = game.flatMap {
            try? URL(fileURLWithPath:$0.path).resourceValues(forKeys:[.volumeIsInternalKey]).volumeIsInternal
        }
        return [.game(chosen:game != nil,found:game.map { FileManager.default.fileExists(atPath:$0.path) } ?? false),
                .engine(missing:needsEngine || requirement != nil,newer:game?.linked != true && (outdated || engineUpdate != nil || needsMetalUpdate)),
                .memory(free:Hardware.free()),.space(free:free.map(Int64.init)),.drive(isInternal:isInternal),.shaders(saved:cache?.files ?? 0),.saves(kept:hasSaves)]
    }
    func fix(_ check:Check) {
        guard !locked else { return }
        switch check.id {
        case "Game": if game == nil { add() } else { locate() }
        case "Engine": page = .setup
        case "Disk space": page = .setup; openSpace()
        default: break
        }
    }
}

/// Something Silvex can do or show, and the words people look for it with.
struct Findable: Identifiable {
    let title:String
    let place:String
    let symbol:String
    var words = ""
    var keys = ""
    var enabled = true
    var on:Binding<Bool>? = nil
    var run:() -> Void = {}
    var id:String { place + title }
    /// Every typed word has to be in it, in English or in the player's language. A title that begins with the text comes first.
    static func rank(_ query:String,title:String,words:String) -> Int? {
        func plain(_ text:String) -> String { text.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:nil) }
        let parts = plain(query).split(separator:" ").map(String.init), name = plain(title), all = name + " " + plain(words)
        guard parts.allSatisfy({ all.contains($0) }) else { return nil }
        guard let first = parts.first else { return 0 }
        return name.hasPrefix(first) ? 0 : name.contains(first) ? 1 : 2
    }
}

extension Store {
    private func open(_ topic:GraphicsTopic) { performanceOpen = false; topicShown = topic; page = .graphics }
    var findable:[Findable] {
        let free = !locked, tune = !locked && canTune
        func setting(_ title:String,_ topic:GraphicsTopic,_ words:String = "") -> Findable { .init(title:title,place:"Graphics",symbol:"display",words:words) { self.open(topic) } }
        func flag(_ path:WritableKeyPath<Options,Bool?>,usual:Bool = false) -> Binding<Bool> {
            Binding(get:{ self.library.options[keyPath:path] ?? usual },set:{ self.library.options[keyPath:path] = $0 == usual ? nil:$0 })
        }
        var all = [Findable]()
        all.append(.init(title:"Play",place:"Game",symbol:"play.fill",words:"start launch run",keys:"⌘↩",enabled:free) { self.launch() })
        all.append(.init(title:"Add a Game…",place:"Game",symbol:"plus",words:"new library import exe folder",keys:"⌘N",enabled:free) { self.add() })
        all.append(.init(title:"Full screen",place:"Game",symbol:"arrow.up.left.and.arrow.down.right",words:"window size",enabled:free && canTune,on:flag(\.fullscreen)))
        all.append(.init(title:"Hide the overlay",place:"Game",symbol:"eye.slash",words:"watermark hide name counter fps overlay hud",enabled:game?.linked != true && library.options.counter != .off && !(locked && library.options.counter == .metal),on:flag(\.hidden)))
        all.append(.init(title:"Ask about open apps",place:"Game",symbol:"macwindow.on.rectangle",words:"memory ram quit browser",enabled:free,on:flag(\.appWarning,usual:true)))
        for (i,item) in Page.allCases.enumerated() where item != .play { all.append(.init(title:item.rawValue,place:"Page",symbol:item.icon,words:"open go",keys:"⌘\(i+1)") { self.show(item) }) }
        if game?.supportsTuning != false {
            all.append(.init(title:"Automatic",place:"Graphics set",symbol:"wand.and.stars",words:"preset recommended auto",enabled:free) { self.pick(0) })
            for id in picks { all.append(.init(title:id == 40 ? "Steady 40" : Preset.find(id).name,place:"Graphics set",symbol:"slider.horizontal.3",words:"preset quality fps",enabled:free) { self.pick(id) }) }
        }
        all += [setting("Resolution",.picture,"1080p 720p 1440p 4k size"),setting("Render scale",.picture,"sharp blurry fps faster"),setting("Sharpness",.picture,"blurry soft"),
                setting("Upscaler",.picture,"metalfx fsr amd"),setting("Hardware ray tracing",.light,"rt light reflections"),setting("Water detail",.light,"sea waves"),
                setting("Motion blur",.light,"smear"),setting("View distance",.light,"far world faster"),setting("Traffic",.light,"cars world"),setting("Crowds",.light,"people world"),
                setting("Steady play",.motion,"heat hot lag fps"),setting("Long session",.motion,"heat hot battery"),setting("Show frame rate",.more,"fps counter hud overlay")]
        all += [.init(title:"Copy Code",place:"Graphics",symbol:"square.and.arrow.up",words:"share settings friend",enabled:tune) { self.copySetup() },
                .init(title:"Enter Code…",place:"Graphics",symbol:"square.and.arrow.down",words:"share settings friend import",enabled:tune) { self.enterSetup() },
                .init(title:"Benchmark",place:"Graphics",symbol:"speedometer",words:"test fps measure speed") { self.page = .graphics; self.performanceOpen = true },
                .init(title:"Keep a Copy…",place:"Saves",symbol:"doc.on.doc.fill",words:"backup save progress",enabled:free && currentSave != nil) { self.show(.saves); self.keepSave() },
                .init(title:"Add a Save…",place:"Saves",symbol:"tray.and.arrow.down.fill",words:"svx friend import",enabled:free && modernEngine) { self.show(.saves); self.pickSave() },
                .init(title:"Add a Mod…",place:"Mods",symbol:"puzzlepiece.extension.fill",words:"plugin asi dll zip",enabled:free && modernEngine) { self.show(.mods); self.pickMod() },
                .init(title:"Free up space",place:"Setup",symbol:"internaldrive.fill",words:"disk storage delete clean",enabled:free) { self.show(.setup); self.openSpace() },
                .init(title:"Check for Updates",place:"Setup",symbol:"arrow.down.circle.fill",words:"version new download") { self.show(.setup); self.checkForUpdate() },
                .init(title:"Keyboard layout",place:"Controls",symbol:"keyboard.fill",words:"azerty qwertz qwerty colemak custom keys wasd zqsd remap change",enabled:free && modernEngine) { self.show(.controls) },
                .init(title:"Language",place:"Setup",symbol:"globe",words:"english translate") { self.show(.setup) },
                .init(title:"Run Setup Again",place:"Setup",symbol:"list.bullet.clipboard.fill",words:"guide first welcome",enabled:free) { self.openGuide() },
                .init(title:"Clean up shaders",place:"Shaders",symbol:"sparkles",words:"cache delete clear reset rebuild",enabled:free && game?.linked != true && (cache?.files ?? 0) > 0) { self.show(.shaders); self.cleanShaders() },
                .init(title:"Uninstall Silvex",place:"Setup",symbol:"trash.fill",words:"delete remove app",enabled:free) { self.show(.setup); self.uninstall() },
                .init(title:"Install Engine Manifest…",place:"Bottles",symbol:"shippingbox.fill",words:"silvex wine engine manifest json",enabled:!self.bottles.locked) { self.show(.bottles); self.bottles.pickManifestFile() },
                .init(title:"New Bottle",place:"Bottles",symbol:"plus.square.fill",words:"silvex prefix windows game d3dmetal dxmt dxvk",enabled:!self.bottles.locked && !self.bottles.engines.isEmpty) { self.show(.bottles); self.bottles.createBottleOpen = true },
                .init(title:"Allot Storage…",place:"Bottles",symbol:"internaldrive.fill",words:"drive disk space sparsebundle allocate storage games",enabled:!self.bottles.locked && self.bottles.selectedBottle != nil) { self.show(.bottles); self.bottles.allotStorageOpen = true },
                .init(title:"Get Help",place:"Help",symbol:"paperplane.fill",words:"telegram support problem crash") { Links.open(Links.help) },
                setting("Scenery flicker fix",.more,"flicker blink distant trees buildings m3 m4"),
                setting("Brighter shadows",.more,"dark shadow sunkissed lighting night"),
                setting("Display aspect / ultrawide",.more,"ultrawide 21:9 16:10 2560x1080 3440x1440 1728x1080"),
                .init(title:"GitHub",place:"About",symbol:"link",words:"source repo repository code") { Links.open(Links.project) }]
        return all
    }
    func show(_ next:Page) { page = next; if next == .shaders { scanCache() } }
    func find(_ query:String) -> [Findable] {
        let all = findable
        guard !query.trimmingCharacters(in:.whitespaces).isEmpty else { return Array(all.prefix(8)) }
        return all.enumerated().compactMap { i,item in
            Findable.rank(query,title:tr(item.title),words:item.title + " " + item.words + " " + tr(item.place)).map { ($0,i,item) }
        }.sorted { ($0.0,$0.1) < ($1.0,$1.1) }.prefix(8).map(\.2)
    }
}

/// Which side of the Controls page to show. Most people play with the keyboard, so that side is first. A controller
/// brings its own side up as soon as it is there. What the player picks stays, until another controller connects.
struct ControlsSide: Equatable {
    static let wait = 1.0
    private(set) var controller = false
    private var picked = false
    private var count = 0
    private var gone:Date?
    mutating func open(_ now:Int) { self = ControlsSide(); see(now) }
    mutating func pick(_ controller:Bool) { self.controller = controller; picked = true }
    mutating func see(_ now:Int,at time:Date = Date()) {
        if now > count { controller = true; picked = false }
        // A short dropout changes nothing.
        if now > 0 { gone = nil } else if count > 0 { gone = time }
        count = now
        if !picked, let gone, time.timeIntervalSince(gone) >= Self.wait { controller = false }
    }
}
