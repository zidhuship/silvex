// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// The parts of the Graphics page.
enum GraphicsTopic: String, CaseIterable { case overview = "Overview", picture = "Picture", light = "Light and world", motion = "Motion", more = "While you play" }

enum Page: String, CaseIterable {
    case play = "Play", bottles = "Bottles", activity = "Activity", graphics = "Graphics", controls = "Controls", mods = "Mods", saves = "Saves", shaders = "Shaders", setup = "Setup"
    var icon: String {
        switch self {
        case .play: return "play.fill"
        case .bottles: return "shippingbox.fill"
        case .activity: return "chart.bar.fill"
        case .graphics: return "display"
        case .controls: return "gamecontroller.fill"
        case .mods: return "puzzlepiece.extension.fill"
        case .saves: return "tray.full.fill"
        case .shaders: return "square.3.layers.3d.top.filled"
        case .setup: return "gearshape.fill"
        }
    }
}

/// Why the last setup stopped, for the Setup page, and the text to send to someone who can help.
struct Failure { let reason: String; let log: String }

/// Turns what a script wrote into the reason it stopped.
enum Report {
    static func bare(_ text: String) -> String {
        let plain = text.replacingOccurrences(of:"\u{1B}\\[[0-9;]*[A-Za-z]",with:"",options:.regularExpression)
        return String(String.UnicodeScalarView(plain.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
    }
    private static func has(_ text: String, _ pattern: String) -> Bool { text.range(of:pattern,options:[.regularExpression,.caseInsensitive]) != nil }
    static func isError(_ line: String) -> Bool {
        has(line,#"(^|\W)(error|fatal|failed|no space left|permission denied|could not|cannot|unable to)(\W|$)"#)
            && !has(line,#"\b(0|no) errors?\b|warning:|^checking "#)
    }
    /// A reason a player can act on, for the common ones.
    static func known(_ line: String) -> String? {
        if let start = line.range(of:"own DLLs are missing: "), let end = line.range(of:" not in ",range:start.upperBound..<line.endIndex) {
            return GameFile.incomplete(String(line[start.upperBound..<end.lowerBound]))
        }
        if has(line,"no space left on device") { return "Your disk is full. Free some space, then try again." }
        if has(line,#"could not resolve host|curl: \((6|7|18|28|35|56)\)|failed to connect|connection (reset|timed out)|network is unreachable"#) { return "A download failed. Check your internet connection, then try again." }
        if has(line,"agree.*license|license.*agree|xcodebuild -license") { return "Apple's developer tools are waiting for their license. Open Terminal, run “sudo xcodebuild -license”, then try again." }
        return nil
    }
    /// What the engine tells about itself while all is well: memory, frames shown, settings in use. It was shown as the reason
    /// a game had stopped when it happened to come last, and explained nothing.
    static func isNews(_ line: String) -> Bool {
        has(line,#"^(\#(EngineName.file)_metal|\#(EngineName.fileBefore)_metal|engine_metal|metal_archive|msync)\b"#) && !isError(line)
    }
    /// The last line is what the script says itself. During setup an earlier error often says what caused it.
    static func reason(_ last: String, lines: [String], setup: Bool, code: Int32) -> String {
        if let clear = known(last) { return clear }
        let recent = setup ? Array(lines.suffix(60)) : []
        if let clear = recent.suffix(8).reversed().lazy.compactMap(known).first { return clear }
        let own = last.isEmpty ? setup ? "Setup stopped with code \(code) and gave no reason. Click Copy Details and send them in the Silvex group." : "The game stopped with code \(code), and the engine gave no reason. Click Copy Details and send them in the Silvex group."
            : Library.plain(last).replacingOccurrences(of:"^error: ",with:"",options:.regularExpression).replacingOccurrences(of:"run ./setup.sh again",with:"try again")
        guard let cause = recent.dropLast().last(where:{ isError($0) && $0 != last }) else { return own }
        return own + "\n\nThe log says: " + String(Library.plain(cause).prefix(300))
    }
    /// For the clipboard. The names of the player and their folders stay out of it.
    static func text(_ reason: String, lines: [String], game: String? = nil, home: String = NSHomeDirectory(), user: String = NSUserName()) -> String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string",nil,&size,nil,0)
        var chip = [CChar](repeating:0,count:max(size,1))
        sysctlbyname("machdep.cpu.brand_string",&chip,&size,nil,0)
        let info = Bundle.main.infoDictionary
        let version = "Silvex \(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let mac = "macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \(String(cString:chip)), \(ProcessInfo.processInfo.physicalMemory/1_073_741_824) GB"
        var text = ([version,mac,"",reason] + (lines.isEmpty ? [] : ["","Last lines:"] + lines.map(Library.plain))).joined(separator:"\n")
        var hidden = [(home,"~"),(user,"<user>")]
        if let game { hidden.insert((URL(fileURLWithPath:game).deletingLastPathComponent().path,"<game folder>"),at:0) }
        for (name,new) in hidden where name.count > 2 {
            text = text.replacingOccurrences(of:name.replacingOccurrences(of:"/",with:"\\"),with:new).replacingOccurrences(of:name,with:new)
        }
        // The same names as in the log: the engine's parts are called Silvex, and no game or company is named.
        for (regex,new) in SessionLog.names { text = regex.stringByReplacingMatches(in:text,range:NSRange(text.startIndex...,in:text),withTemplate:new) }
        return text
    }
}

// Drain both output streams, retaining only the last diagnostic and real sample lines.
enum Session {
    /// What a game says goes to this file, not to a pipe that ends with Silvex: a game that is suspended while Silvex quits
    /// would find nobody listening when it runs again, and the next thing it said could end it. The next Silvex reads on here.
    static let kept = Library.directory.appendingPathComponent("Session.out")

    /// What a game or setup says, line by line, and what is kept of it for a failure.
    private final class Heard {
        let output: (String) -> Void, queue: (ShaderTick) -> Void, load: (ShaderLoad) -> Void, sample: (Sample) -> Void
        var line = Data()
        var last = "", crashed = false, lines = [String]()
        // What came right before a crash and its first lines. A game's own crash report pushes them out of the last lines.
        var fall = [String](), after = 0
        init(output: @escaping (String) -> Void, queue: @escaping (ShaderTick) -> Void, load: @escaping (ShaderLoad) -> Void, sample: @escaping (Sample) -> Void) {
            self.output = output; self.queue = queue; self.load = load; self.sample = sample
        }
        // The engine's own log lines start with a time, sometimes after a colour code. They explain nothing to a player.
        private func log(_ text: String) -> Bool {
            text.range(of:"^(\u{1B}\\[[0-9;]*m)*[0-9]{4}-[0-9]{2}-[0-9]{2}T",options:.regularExpression) != nil
        }
        private func consume(_ chunk: Data) {
            let text = String(decoding:chunk,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
            output(text)
            let tick = ShaderTick.read(text)
            if let tick { queue(tick) }
            let step = ShaderLoad.read(text)
            if let step { load(step) }
            if text.contains("unhandled exception"), !crashed { crashed = true; fall = lines.suffix(30); after = 40 }
            if let value = Sample.read(text) { sample(value) }
            else if tick == nil && step == nil && !text.isEmpty && !log(text) && !Report.isNews(Report.bare(text)) {
                last = String(Report.bare(text).prefix(600))
            }
            // The end of the output, for “Copy Details”. Progress lines say nothing about a failure.
            if !text.isEmpty, tick == nil, step == nil, !text.hasPrefix("SX_PERCENT") {
                lines.append(String(Report.bare(text).prefix(400)))
                if after > 0 { after -= 1; fall.append(lines[lines.count-1]) }
                if lines.count > 200 { lines.removeFirst(100) }
            }
        }
        func feed(_ data: Data) {
            line.append(data)
            while let n = line.firstIndex(of:10) {
                consume(line[..<n])
                line = line[line.index(after:n)...]
            }
            if line.count > 8192 { line.removeAll() }
        }
        func finish() { if !line.isEmpty { consume(line); line.removeAll() } }
    }
    /// Reads a file that grows, from a place in it, until nothing is alive that could write more. Looks ten times a second
    /// for more, and once a second whether the writer is still there.
    private static func tail(_ url: URL, from: UInt64, heard: Heard, alive: () -> Bool) {
        let file = try? FileHandle(forReadingFrom:url)
        try? file?.seek(toOffset:from)
        var idle = 0
        // A pool per read: this thread has none of its own, and what a read leaves behind would stay until the game ends.
        while autoreleasepool(invoking:{
            if let data = try? file?.read(upToCount:65536), !data.isEmpty { heard.feed(data); idle = 0; return true }
            idle += 1
            if idle % 10 == 0, !alive() {
                // What it said last, between the look for more and its end.
                if let data = try? file?.read(upToCount:1 << 20), !data.isEmpty { heard.feed(data) }
                return false
            }
            usleep(100_000)
            return true
        }) { }
        heard.finish()
    }
    /// The game an earlier Silvex started and left suspended: what it says from now on, until it has ended. Its exit code
    /// went to nobody, so an end is an end.
    static func adopt(_ url: URL = kept, from: UInt64, alive: () -> Bool, output: @escaping (String) -> Void = { _ in }, queue: @escaping (ShaderTick) -> Void = { _ in }, load: @escaping (ShaderLoad) -> Void = { _ in }, sample: @escaping (Sample) -> Void) {
        tail(url,from:from,heard:Heard(output:output,queue:queue,load:load,sample:sample),alive:alive)
    }
    /// With `kept`, what the program says is written to that file and read from there, and the session ends with the program
    /// Silvex started. Without, through a pipe, until everything that could write to it has ended.
    static func run(_ job: Job, setup: Bool = false, kept: URL? = nil, output: @escaping (String) -> Void = { _ in }, queue: @escaping (ShaderTick) -> Void = { _ in }, load: @escaping (ShaderLoad) -> Void = { _ in }, sample: @escaping (Sample) -> Void) throws {
        let task = job.process()
        let start = Date()
        defer { Running.end(); Running.sweep(since:start) }
        let pipe = Pipe()
        if let kept {
            // Emptied for each game. Every process of the game writes at its end.
            let file = open(kept.path,O_WRONLY | O_CREAT | O_TRUNC | O_APPEND | O_NOFOLLOW | O_CLOEXEC,0o600)
            guard file >= 0 else { throw Problem("Silvex cannot write in its own folder.") }
            let handle = FileHandle(fileDescriptor:file,closeOnDealloc:true)
            task.standardOutput = handle
            task.standardError = handle
        } else {
            task.standardOutput = pipe
            task.standardError = pipe
        }
        try task.run()
        Running.begin(task.processIdentifier)
        pipe.fileHandleForWriting.closeFile()
        let heard = Heard(output:output,queue:queue,load:load,sample:sample)
        if let kept { tail(kept,from:0,heard:heard) { task.isRunning } }
        else {
            while true {
                let data = pipe.fileHandleForReading.availableData
                if data.isEmpty { break }
                heard.feed(data)
            }
            heard.finish()
        }
        task.waitUntilExit()
        if task.terminationStatus != 0 {
            if heard.crashed { throw Problem("The game stopped unexpectedly. If this keeps happening, choose Automatic in Graphics, then change one setting at a time.",lines:["The crash:"] + heard.fall + ["","The end:"] + heard.lines.suffix(100)) }
            throw Problem(Report.reason(heard.last,lines:heard.lines,setup:setup,code:task.terminationStatus),lines:heard.lines.suffix(100))
        }
    }
}

@MainActor final class Store: ObservableObject {
    @Published var library = Library() {
        didSet {
            guard persistent else { return }
            do { try library.save() } catch { problem = error.localizedDescription }
            if tracking, library.options.live != oldValue.options.live { writeLive() }
            // The three settings that also change while the game runs.
            if tracking, library.graphics.live != oldValue.graphics.live {
                writeLive()
                log.note("Upscaler: " + library.graphics.upscales.name + (library.graphics.extraSharp == true ? ", extra sharpening" : library.graphics.details ? ", fine detail" : ""))
            }
        }
    }
    @Published var page = Page.play
    @Published var topicShown = GraphicsTopic.overview
    /// The search over the window, ⌘K.
    @Published var searching = false
    /// The log in place of the ready check, on the Play page.
    @Published var logOpen = false
    // The step of the first setup, 0 to 4. Nil when it is closed.
    @Published var guide: Int?
    // What an earlier install left, while Silvex asks about it.
    @Published var earlier: [Earlier] = []
    @Published var language = Language.saved {
        didSet {
            Language.current = language
            if !isPreview { UserDefaults.standard.set(language.rawValue,forKey:Language.key) }
        }
    }
    @Published var busy = "" {
        didSet {
            guard busy.isEmpty, !savesToAdd.isEmpty else { return }
            let waiting = savesToAdd
            savesToAdd = []
            DispatchQueue.main.async { self.addSaves(waiting) }
        }
    }
    @Published var status = ""
    @Published var problem: String? { didSet { if problem == nil { problemLog = nil } } }
    /// What “Copy Details” in the message copies.
    @Published var problemLog: String?
    @Published var setupFailure: Failure?
    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text,forType:.string)
    }
    @Published var sample: Sample?
    @Published var gpu: Int?
    @Published var ram: Double?
    @Published var heat = ProcessInfo.processInfo.thermalState
    @Published var scene: NSImage?
    /// What changes while the game runs, so that a warm Mac keeps its speed.
    @Published var steady: SteadyPlay?
    /// The same with its last seconds, which change all the time and draw nothing.
    private var pacing: SteadyPlay?
    /// What the last game or setup said, for the Play page and for someone who helps.
    let log = SessionLog()
    @Published var logLines = [String]()
    var logSaved = Date.distantPast
    private var sceneDate: Date?
    private var played: PlayLog?
    private var warnedBackup = false
    @Published var verified = false
    @Published var benchmark = Benchmark()
    @Published var measuring = false
    @Published var performanceOpen = false
    @Published var testLength = TestLength.quick
    var testedGraphics: Graphics?
    @Published var recovery = false
    // Large apps that are open while the player clicks Play. The panel is on screen while there are any.
    @Published var openApps = [OpenApp]()
    @Published var appsToQuit = Set<pid_t>()
    @Published var quitting = false
    @Published var quitNote = ""
    private var heldApproval: GameFile?
    // Setup → Free up space. Nil while Silvex is still looking.
    @Published var spaceOpen = false
    @Published var space: [SpaceItem]?
    @Published var spaceChosen = Set<String>()
    @Published var spaceNote = ""
    @Published var clearing = false
    @Published var mods = ModLibrary()
    @Published var modNote = ""
    /// The saves the game has now, and the .svx files in Silvex's own folder.
    @Published var currentSave: SaveInfo?
    @Published var saveCopies = [SaveCopyFile]()
    @Published var savesRead = false
    @Published var saveNote = ""
    nonisolated static let saveFolder = Library.directory.appendingPathComponent("Save files",isDirectory:true)
    /// Files that were opened in Finder while something else was going on.
    private var savesToAdd = [URL]()
    @Published var update = SelfUpdate.State.idle
    /// What a friend's code replaced, until the player changes something else.
    @Published private var beforeShared: (game:UUID?,automatic:Bool,old:SharedSetup,new:SharedSetup)?
    var canTune: Bool { game?.supportsTuning == true }
    var enhanced: Bool {
        if isPreview { return true }
        if game?.linked == true { return canTune }
        guard !library.engine.isEmpty else { return false }
        return FileManager.default.fileExists(atPath:library.engine + "/.silvex-studio")
    }
    var managed: Bool {
        guard !library.engine.isEmpty, game?.linked != true else { return false }
        return URL(fileURLWithPath:library.engine).standardizedFileURL.path == Installer.root.standardizedFileURL.path
    }
    var isPreview = false
    var diskSpace: String {
        if isPreview { return "Example installation" }
        guard let n = try? FileManager.default.homeDirectoryForCurrentUser
                .resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity else { return "Space unknown" }
        return ByteCountFormatter.string(fromByteCount:Int64(n),countStyle:.file) + " free"
    }
    func locate() {
        guard !locked, let game, !game.linked,
              let url = pick(title:"Locate the same game folder or executable",folder:false) else { return }
        do {
            try library.relocate(url)
            confirmed.remove(game.id)
            approvedFiles[game.id] = nil
            resetStatus()
            status = "Game location updated"
        } catch { problem = error.localizedDescription }
    }
    func restoreProfile() {
        guard !locked, game?.previous != nil else { return }
        library.restorePrevious()
        recovery = false
        status = "Restored last successful profile"
    }
    // MARK: Share settings

    private var setup: SharedSetup { SharedSetup(graphics:library.graphics,steadiness:library.options.steadiness) }
    var canUndoShared: Bool { beforeShared.map { $0.game == game?.id && $0.new == setup } ?? false }
    /// The player built the optional FSR 4 part of the engine (docs/performance.md).
    var hasFSR4: Bool { !library.engine.isEmpty && FileManager.default.fileExists(atPath:library.engine + "/target/metal-fsr4/fsr4-root") }
    /// Six characters for most settings.
    var setupCode: String { setup.short }
    func copySetup() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(setupCode,forType:.string)
    }
    /// Asks for a code. One that was just copied is already filled in: the clipboard is read only on this click.
    func enterSetup() {
        guard !locked, canTune || game == nil else { return }
        let copied = NSPasteboard.general.string(forType:.string).flatMap { try? SharedSetup.find(String($0.prefix(2000))) }
        let field = NSTextField(string:copied?.short ?? "")
        field.frame.size = CGSize(width:280,height:28)
        field.font = .monospacedSystemFont(ofSize:16,weight:.semibold)
        field.placeholderString = "K7M2QX"
        let alert = NSAlert()
        alert.accessoryView = field
        alert.messageText = tr("Enter a code")
        alert.informativeText = tr("Type or paste the code from your friend. You see what it changes first.")
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle:tr("Continue"))
        alert.addButton(withTitle:tr("Cancel")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard !locked else { return }
        do {
            var new = try SharedSetup.find(field.stringValue)
            if !Graphics.supportsLargeOutput { new.graphics = new.graphics.standardOutput }
            guard confirm("Use these settings?",new.summary + "\nThey replace your graphics settings. You can undo this on the Graphics page.",button:"Use Settings") else { return }
            use(new)
        } catch { problem = error.localizedDescription }
    }
    func use(_ new: SharedSetup) {
        beforeShared = (game?.id,library.automatic,setup,new)
        library.graphics = new.graphics
        library.options.steadiness = new.steadiness
    }
    func undoShared() {
        guard !locked, canUndoShared, let last = beforeShared else { return }
        beforeShared = nil
        library.graphics = last.old.graphics
        library.options.steadiness = last.old.steadiness
        if last.automatic { library.automatic = true }
    }

    // MARK: Mods

    private func changeMods(_ work: (inout ModLibrary) throws -> Void) {
        guard !locked, !isPreview else { return }
        do { try work(&mods) } catch { problem = error.localizedDescription }
    }
    func pickMod() {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.title = tr("Add a Mod")
        // Where a download is. The last folder used is often the game's.
        panel.directoryURL = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { addMods(panel.urls) }
    }
    func addMods(_ urls: [URL]) {
        guard !locked, !isPreview, modernEngine, !urls.isEmpty else { return }
        page = .mods
        modNote = ""
        busy = "Adding the mod…"
        var next = mods
        DispatchQueue.global(qos:.userInitiated).async {
            var names = [String](), failed: String?
            for url in urls {
                let before = next
                do { names += try next.add(url) } catch { next = before; failed = error.localizedDescription }
            }
            DispatchQueue.main.async {
                self.busy = ""
                self.mods = next
                if !names.isEmpty { self.modNote = "Added \(names.joined(separator:", "))." }
                if let failed { self.problem = failed }
            }
        }
    }
    func setMod(_ mod: Mod,_ enabled: Bool) { changeMods { try $0.set(mod.id,enabled:enabled) } }
    func setMods(_ on: Bool) { changeMods { try $0.turn(on) } }
    func removeMod(_ mod: Mod) {
        guard !locked, confirm("Remove \(mod.name)?","Its settings go too. You can add it again from your download.",button:"Remove") else { return }
        modNote = ""
        changeMods { try $0.remove(mod.id) }
    }
    func openModSettings(_ mod: Mod) {
        guard !isPreview, let name = mod.settings.first else { return }
        NSWorkspace.shared.open([mods.folder(mod).appendingPathComponent(name)],withApplicationAt:URL(fileURLWithPath:"/System/Applications/TextEdit.app"),configuration:NSWorkspace.OpenConfiguration())
    }
    func showMods() {
        guard !isPreview else { return }
        NSWorkspace.shared.open(FileManager.default.fileExists(atPath:mods.on.path) ? mods.on : mods.root)
    }
    /// What the next game loads.
    var activeMods: URL? { modernEngine && game?.linked != true ? mods.active : nil }

    // MARK: Saves

    func readSaves() {
        guard !isPreview, modernEngine else { return }
        DispatchQueue.global(qos:.userInitiated).async {
            let title = SaveFiles.titles(in:Library.saves).first
            let now = title.flatMap { try? SaveFiles.read($0,in:Library.saves) }.map { SaveFiles.info($0.contents,saved:$0.saved,name:"",origin:.copy) }
            let copies = SaveFiles.list(Self.saveFolder)
            DispatchQueue.main.async { self.currentSave = now; self.saveCopies = copies; self.savesRead = true }
        }
    }
    /// Work on save files away from the main thread, with nothing else able to start meanwhile.
    private func workOnSaves(_ words: String,_ work: @escaping () throws -> Void,done: @escaping () -> Void) {
        guard !locked, !isPreview, modernEngine else { return }
        busy = words
        saveNote = ""
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                self.busy = ""
                switch result {
                case .success: done()
                case .failure(let error): self.problem = error.localizedDescription
                }
                self.readSaves()
            }
        }
    }
    private func ask(_ title: String,_ details: String,name: String,button: String) -> String? {
        let field = NSTextField(string:name)
        field.frame.size = CGSize(width:280,height:26)
        let alert = NSAlert()
        alert.accessoryView = field
        alert.messageText = tr(title)
        alert.informativeText = tr(details)
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle:tr(button))
        alert.addButton(withTitle:tr("Cancel")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return SaveFiles.safe(field.stringValue)
    }
    private var saveName: String { "Save " + Date().formatted(.iso8601.year().month().day()) }
    func keepSave() {
        guard !locked, let title = currentSave?.title, let name = ask("Keep a copy","Give it a name, so that you find it again.",name:saveName,button:"Keep") else { return }
        workOnSaves("Copying your saves…") { try SaveFiles.keep(title,in:Library.saves,folder:Self.saveFolder,name:name,origin:.copy) } done: { self.saveNote = "Kept as \(name)." }
    }
    /// The saves of now, or one of the copies, as a file wherever the player wants it.
    func exportSave(_ copy: SaveCopyFile? = nil) {
        guard !locked, !isPreview, copy != nil || currentSave != nil else { return }
        let panel = NSSavePanel()
        panel.title = tr("Send to a Friend")
        panel.message = tr("Your friend opens this file in Silvex and plays on from here.")
        panel.nameFieldStringValue = (copy.map { $0.info.origin == .copy || $0.info.origin == .added ? SaveFiles.safe($0.info.name) : saveName } ?? saveName) + "." + SaveFiles.ending
        panel.directoryURL = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
        guard panel.runModal() == .OK, var url = panel.url else { return }
        if url.pathExtension.lowercased() != SaveFiles.ending { url.appendPathExtension(SaveFiles.ending) }
        let title = currentSave?.title, name = url.deletingPathExtension().lastPathComponent
        workOnSaves("Writing the save file…") {
            if let copy {
                let (old,contents) = try SaveFiles.open(copy.url)
                try SaveFiles.write(contents,info:SaveFiles.info(contents,saved:old.saved,name:name,origin:.copy),to:url)
            } else {
                guard let title, let now = try SaveFiles.read(title,in:Library.saves) else { throw NothingToBackUp() }
                try SaveFiles.write(now.contents,info:SaveFiles.info(now.contents,saved:now.saved,name:name,origin:.copy),to:url)
            }
        } done: { self.saveNote = "Ready to send: \(url.lastPathComponent)"; NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    func pickSave() {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.title = tr("Add a Save")
        panel.directoryURL = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = SaveFiles.endings.map { UTType(filenameExtension:$0) ?? .data }
        if panel.runModal() == .OK { addSaves(panel.urls) }
    }
    /// From the page, a drop or a double-click in Finder. The file is checked and copied first, and used only after a yes.
    func addSaves(_ urls: [URL]) {
        guard !isPreview, !urls.isEmpty else { return }
        guard modernEngine else { problem = "Save files need the engine that comes with Silvex. Install it in Setup."; return }
        guard !locked else {
            if tracking { problem = "Finish your game first. Then open the save file again." } else { savesToAdd += urls }
            return
        }
        page = .saves
        var added = [SaveCopyFile]()
        workOnSaves("Checking the save file…") {
            let here = SaveFiles.list(Self.saveFolder)
            for url in urls {
                let (info,contents) = try SaveFiles.open(url)
                // The same saves twice are one copy.
                if let same = here.first(where:{ $0.info.title == info.title && $0.info.bytes == info.bytes && (try? SaveFiles.open($0.url).contents) == contents }) { added.append(same); continue }
                var new = info
                new.origin = .added
                new.name = SaveFiles.safe(info.name.isEmpty ? url.deletingPathExtension().lastPathComponent : info.name)
                new.made = Date()
                let place = SaveFiles.free(new.name,in:Self.saveFolder)
                try SaveFiles.write(contents,info:new,to:place)
                added.append(SaveCopyFile(url:place,info:new,size:0))
            }
        } done: {
            self.saveNote = "Added \(added.map(\.info.name).joined(separator:", "))."
            if added.count == 1 { self.useSave(added[0]) }
        }
    }
    func useSave(_ copy: SaveCopyFile) {
        guard !locked else { return }
        let name = copy.info.origin == .automatic || copy.info.origin == .replaced ? tr("this copy") : copy.info.name
        guard confirm("Play with \(name)?","It takes the place of the saves in the game now. Silvex keeps a copy of those first, so you can switch back.",button:"Play with This") else { return }
        workOnSaves("Switching saves…") { try SaveFiles.use(copy.url,in:Library.saves,folder:Self.saveFolder,keptName:"Before switching") }
            done: { self.saveNote = "The game now has this save. Load it from the game's own menu." }
    }
    func removeSave(_ copy: SaveCopyFile) {
        guard !locked, confirm("Remove this save file?","It goes to the Trash. The saves in the game stay.",button:"Remove") else { return }
        do { try FileManager.default.trashItem(at:copy.url,resultingItemURL:nil) } catch { problem = error.localizedDescription }
        readSaves()
    }
    /// After each game: a copy of what it saved, and a word when it saved nothing although it ran for a while.
    private func keepAfterGame(_ began: Date) {
        guard !isPreview, modernEngine, game?.linked != true else { return }
        let long = Date().timeIntervalSince(began) > 600
        DispatchQueue.global(qos:.utility).async {
            guard let title = SaveFiles.titles(in:Library.saves).first else {
                if long { DispatchQueue.main.async { self.log.note("the game made no save") } }
                return
            }
            let result = Result { try SaveFiles.keep(title,in:Library.saves,folder:Self.saveFolder,name:"Automatic",origin:.automatic) }
            let saved = (try? SaveFiles.read(title,in:Library.saves))??.saved
            DispatchQueue.main.async {
                if case .failure(let error) = result { self.saveNote = "The saves were not copied after the game. \(error.localizedDescription)" }
                if long, let saved, saved < began { self.saveNote = "The game did not save in the last session. It saves at certain points, or from its own menu." }
                self.readSaves()
            }
        }
    }

    // MARK: Updates

    /// The only place where Silvex itself goes online, and only after a click.
    func checkForUpdate() {
        guard !isPreview else { return }
        switch update { case .checking, .loading, .installing: return; default: break }
        page = .setup
        update = .checking
        Task { @MainActor in
            do {
                let found = try await SelfUpdate.check(current:SelfUpdate.version)
                update = found.map { .found($0) } ?? .current
            } catch { update = .failed(error.localizedDescription) }
        }
    }
    func installUpdate(_ release: Release) {
        guard !locked, !isPreview, case .found = update else { return }
        guard confirm("Install Silvex \(release.version)?","Silvex downloads it from GitHub, checks it, then opens again. Your games, saves, mods and settings stay.",button:"Install") else { return }
        update = .loading(release,0)
        busy = "Installing the update…"
        let app = Bundle.main.bundleURL
        Task { @MainActor in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Silvex update " + UUID().uuidString,isDirectory:true)
            defer { try? FileManager.default.removeItem(at:folder) }
            do {
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let image = try await SelfUpdate.download(release,into:folder) { part in
                    DispatchQueue.main.async { if case .loading = self.update { self.update = .loading(release,part) } }
                }
                update = .installing(release)
                try await Task.detached { try SelfUpdate.install(image,over:app,version:release.version) }.value
                busy = ""
                SelfUpdate.restart(app)
            } catch {
                busy = ""
                update = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Free up space

    func openSpace() {
        guard !locked else { return }
        spaceOpen = true; space = nil; spaceChosen = []; spaceNote = ""
        lookForSpace()
    }
    private func lookForSpace() {
        DispatchQueue.global(qos:.userInitiated).async {
            let found = SpaceSaver.scan()
            DispatchQueue.main.async { self.space = found; self.spaceChosen.formIntersection(found.map(\.id)) }
        }
    }
    func clearSpace() {
        let chosen = (space ?? []).filter { spaceChosen.contains($0.id) }
        // Never while the game runs: it writes shaders and the log.
        guard !locked, !clearing, !isPreview, !chosen.isEmpty else { return }
        clearing = true
        if chosen.contains(where:{ $0.id == "logs" }) { log.forget(); showLog() }
        DispatchQueue.global(qos:.userInitiated).async {
            let (gone,failed) = SpaceSaver.clear(chosen)
            DispatchQueue.main.async {
                self.clearing = false
                self.spaceChosen = []
                let size = ByteCountFormatter.string(fromByteCount:gone,countStyle:.file)
                self.spaceNote = failed.isEmpty ? "Cleared \(size)." + (chosen.contains(where:\.trash) ? " Empty the Trash to free the space of the backups." : "")
                    : "Could not clear \(failed.joined(separator:", ")). It is still there."
                self.lookForSpace()
                self.scanCache()
            }
        }
    }
    func startMeasurement() {
        guard tracking, !measuring, sample?.time != nil, !missing else { return }
        benchmark = Benchmark(length:testLength)
        testedGraphics = game?.pendingProfile ?? library.graphics
        measuring = true
    }
    func handleSample(_ value:Sample) {
        guard tracking else { return }
        // Nobody sees Silvex behind a full-screen game, so nothing is drawn then. The log and the pacing go on.
        if seen || sample == nil { sample = value }
        if held == .resuming { held = Suspend.next(held,.frame) }
        if let now = Hardware.gpu() { gpuMean = gpuMean.map { $0 * 0.9 + Double(now) * 0.1 } ?? Double(now) }
        if Date() >= steadyAfter { keepSteady(value) }
        if ahead != nil { ahead = nil }
        sampleAt = Date()
        log.add(value,note:logNote)
        played = played ?? PlayLog()
        played?.add(value)
        guard measuring else { return }
        let thermal = ProcessInfo.processInfo.thermalState
        benchmark.record(value,settled:shaders.settled && !missing,
                         constrained:memoryConstrained,thermal:thermal == .serious || thermal == .critical,
                         gpu:gpu,pressure:Hardware.pressure(),measuringShaders:!missing && shaders.latest != nil)
        if benchmark.complete {
            measuring = false
            if let config = testedGraphics, let result = RunReport(benchmark,profile:config,engine:engineBuild) {
                library.edit { $0.results = Array(([result] + ($0.results ?? [])).prefix(6)) }
            }
        }
    }
    @Published var shaders = ShaderQueue()
    @Published var cache: CacheSummary?
    @Published var cacheError = ""
    @Published var scanning = false
    @Published var tracking = false
    @Published var missing = false
    @Published var waiting = false
    @Published var installing = false
    @Published var stopping = false
    /// A game stopped where it is, to go on later. See `Suspend`.
    @Published private(set) var held = Suspend.Phase.playing
    private(set) var heldSince: Date?
    /// What to tell the player while a game is suspended: macOS may restart by itself and end it.
    private(set) var restartWarning: String?
    /// The engine said that the game's clock stands. Older engines cannot, and the game then finds the time gone by.
    private(set) var clockHeld = false
    /// The same word for the thread that waits for it before it stops the game.
    private let holdAnswer = Suspend.Answer()
    /// Whether this session's engine takes its own window away when it holds. Nil until it was looked up.
    private var engineAnswers: Bool?
    /// The engine took the suspended game's window and its icon in the Dock away. Otherwise both are still macOS's to show.
    private(set) var hiddenByEngine = false
    /// Steady play reads nothing until then: the first readings after a stop cover the stop.
    private var steadyAfter = Date.distantPast
    @Published var autoPlay = false
    var pendingGame: UUID?
    @Published var requirement: Requirement?
    /// What setup still needs. Nil until the first check finishes.
    @Published var absent: Set<Requirement>?
    @Published var packed = PackedEngine.usable() != nil
    /// The engine installs by itself once, as soon as nothing is missing. After a problem the button does it.
    var startedByItself = false
    @Published var setupProgress = SetupProgress()
    @Published var showSetupPanel = false
    var setupID = UUID()
    private var launchStart = Date.distantPast
    @Published var launchSeconds = 0
    /// Every shader is being made before the game starts. Nil when that is over, or was done before.
    @Published var loading: ShaderLoad?
    /// Shaders of the last sessions that are missing, such as after an update. The game opens once they are made.
    @Published var ahead: ShaderLoad?
    func receive(ahead step: ShaderLoad) {
        guard tracking, loading == nil else { return }
        guard step.done else { ahead = step; return }
        guard ahead != nil else { return }
        ahead = nil
        launchStart = Date()
        launchSeconds = 0
        giveUp(sessionID)
    }
    var launchNote: String {
        if ahead != nil { return "Getting shaders ready. The game opens after this." }
        if loading != nil { return "Loading every shader. About 20 minutes, only once." }
        if sample != nil { return "Frames detected. Waiting for the shader queue." }
        if launchSeconds >= 30 { return "First launch can take a few minutes while the engine builds components." }
        return "Starting the engine. Waiting for the first frame."
    }
    func skipAutoPlay() {
        autoPlay = false
        pendingGame = nil
    }
    @Published var toolkit: URL?
    static func isOwn(_ engine: String) -> Bool {
        let path = URL(fileURLWithPath:engine).standardizedFileURL.path
        return ![Installer.root,Installer.previous].contains { $0.standardizedFileURL.path == path }
    }
    private var scanDate = Date.distantPast
    private var sessionID = UUID()
    private var queueDate = Date.distantPast
    private var scanID = UUID()
    var shaderTitle: String {
        if loading != nil { return "Loading every shader" }
        if missing { return "Queue data unavailable" }
        if shaders.settled { return "Queue clear" }
        if let last = shaders.latest { return last.left > 0 ? "Compiling shaders" : "Checking the queue" }
        return tracking ? "Waiting for the engine" : "No session running"
    }
    private var memoryWatch: DispatchSourceMemoryPressure?
    private var memoryConstrained = false
    /// macOS warns through every session of this game on 16 GB, so only its last word lightens the world.
    private var memoryCritical = false
    /// The graphics use jumps between 0 and 90 % within a second. This follows it slowly, for the log.
    private(set) var gpuMean: Double?
    private var persistent = false
    private var sampleAt = Date.distantPast
    private var confirmed = Set<UUID>()
    private var approvedFiles = [UUID:GameFile]()
    var locked: Bool { !busy.isEmpty }
    var game: Game? { library.current }
    var preset: Preset { library.preset }
    var needsEngine: Bool { game?.linked != true && library.engine.isEmpty }
    /// The engine of an earlier Silvex, while this copy carries a newer one.
    var outdated: Bool {
        guard !isPreview, !library.engine.isEmpty, game?.linked != true, Installer.root != Installer.previous else { return false }
        return URL(fileURLWithPath:library.engine).standardizedFileURL.path == Installer.previous.standardizedFileURL.path
    }
    /// This copy of Silvex carries a newer build of the engine that is installed.
    var engineUpdate: String? {
        guard !isPreview, managed, packed, let new = PackedEngine.usable()?.version,
              let text = try? String(contentsOf:Installer.root.appendingPathComponent(".silvex-prebuilt"),encoding:.utf8) else { return nil }
        let old = text.trimmingCharacters(in:.whitespacesAndNewlines)
        // Without the last mark the files may be half old, half new.
        return new == old && Installer.ready ? nil : new
    }
    /// An engine update that was interrupted. Playing it could mix old and new files.
    var unfinishedEngine: Bool { !isPreview && managed && packed && !Installer.ready }
    /// The included engine has its own key editor, pad options and shared keyboard and pad.
    var modernEngine: Bool {
        if isPreview { return true }
        return game?.linked != true && !library.engine.isEmpty && FileManager.default.fileExists(atPath:library.engine + "/.silvex-next")
    }
    var needsMetalUpdate: Bool { managed && !Installer.hasMetalUpdate(at:Installer.root) }
    var needsSmoothUpdate: Bool { managed && !Installer.hasSmoothUpdate(at:Installer.root) }
    var needsSteadyUpdate: Bool { managed && !Installer.hasSteadyUpdate(at:Installer.root) }
    var needsAudioUpdate: Bool { managed && !Installer.hasAudioUpdate(at:Installer.root) }
    var readyLabel: String {
        if installing { return setupProgress.summary }
        if tracking {
            if held == .suspending { return "Suspending" }
            if held == .suspended { return "Suspended · " + Suspend.length(since:heldSince ?? Date()) + " · Resume to go on from this frame" }
            if held == .resuming { return "Resuming" }
            if measuring {
                return benchmark.started ? "Benchmark · \(SetupProgress.clock(Int(benchmark.seconds))) / \(SetupProgress.clock(benchmark.length.rawValue))" : "Benchmark · waiting for shaders"
            }
            if let latest = shaders.latest, latest.left > 0 {
                return "Compiling shaders · \(shaders.percent) · \(latest.left) left"
            }
            if let loading { return "Loading every shader · \(Int(loading.fraction * 100))%" }
            if let ahead { return "Getting shaders ready · \(Int(ahead.fraction * 100))% · The game opens after this" }
            if missing { return "Engine running · Queue data unavailable" }
            if shaders.latest == nil && sample == nil {
                return "Starting the engine · \(SetupProgress.clock(launchSeconds))"
            }
            if shaders.settled { return "Engine running · Shader queue clear" }
        }
        if !busy.isEmpty { return busy }
        if !status.isEmpty { return status }
        if game == nil { return "Bring a game you own" }
        if needsEngine { return "Get the engine to play" }
        if needsMetalUpdate { return "Update the engine to fix shader loading" }
        return game?.linked == true ? "Linked launcher" : "Ready to play"
    }
    let bottles: BottlesModel
    init(preview: Bool = false) {
        bottles = BottlesModel(preview: preview)
        Language.current = language
        if preview {
            isPreview = true
            library.games = [Game(name:"Your game",path:"Example.exe",preset:7)]
            library.engine = "Engine"
            status = "Ready to play"
            return
        }
        do {
            library = try Library.openForUpgrade()
            recovery = game?.pendingProfile != nil
            if recovery { status = "Session interrupted · Check Graphics" }
            Installer.look()
            if library.engine.isEmpty && Installer.ready { library.engine = Installer.root.path }
            persistent = true
            followEngine()
            useIncluded()
            let step = UserDefaults.standard.object(forKey:"GuideStep") as? Int
            if Self.wantsGuide(library,seen:UserDefaults.standard.bool(forKey:"GuideSeen"),step:step) { guide = max(0,min(4,step ?? 0)) }
            lookForEarlier()
            adoptSuspended()
            Running.clean()
        } catch {
            problem = "Cannot read Library.json. Your original file will be preserved. \(error.localizedDescription)"
        }
        let watch = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical,.normal],queue:.main)
        watch.setEventHandler { [weak self] in
            guard let self, let event = self.memoryWatch?.data else { return }
            self.memoryConstrained = event.contains(.warning) || event.contains(.critical)
            self.memoryCritical = event.contains(.critical)
        }
        memoryWatch = watch
        watch.resume()
        scanCache()
        refresh()
        checkSteps()
    }

    // MARK: First setup

    /// Only for someone new: no game yet, or in the middle of it when Silvex was closed. Finished or skipped, it stays away.
    static func wantsGuide(_ library: Library, seen: Bool, step: Int?) -> Bool { !seen && (library.games.isEmpty || step != nil) }
    /// True until the check has found that nothing is missing for the engine.
    var engineStepsLeft: Bool { absent?.isEmpty != true }
    func openGuide() { guard !locked else { return }; page = .play; showGuide(0) }
    func showGuide(_ step: Int) {
        guide = max(0,min(4,step))
        if !isPreview { UserDefaults.standard.set(guide,forKey:"GuideStep") }
        checkSteps()
    }
    /// During the first setup another choice takes the place of the wrong one, which was never played.
    func changeGuideGame() {
        let old = game
        add()
        guard let old, let new = game, old.id != new.id, old.lastPlay == nil,
              isPreview || !UserDefaults.standard.bool(forKey:"GuideSeen") else { return }
        library.games.removeAll { $0.id == old.id }
    }
    func changeGuideConsoleGame() {
        let old = game
        addConsoleGame()
        guard let old, let new = game, old.id != new.id, old.lastPlay == nil,
              isPreview || !UserDefaults.standard.bool(forKey:"GuideSeen") else { return }
        library.games.removeAll { $0.id == old.id }
    }
    func closeGuide(play: Bool = false) {
        guide = nil
        if !isPreview {
            UserDefaults.standard.set(true,forKey:"GuideSeen")
            UserDefaults.standard.removeObject(forKey:"GuideStep")
        }
        // The main screen comes first, then the questions before a game.
        if play { DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { self.launch() } }
    }

    // MARK: Files of an earlier install

    private static let copyKey = "InstalledCopy"
    private var installed: Earlier.Copy? { Earlier.Copy(app:Bundle.main.bundleURL,build:Bundle.main.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "") }
    private func lookForEarlier() {
        guard let now = installed else { return }
        let found = Earlier.find(in:Library.directory)
        if Earlier.asks(last:Earlier.Copy(UserDefaults.standard.string(forKey:Self.copyKey)),now:now,found:!found.isEmpty) { earlier = found }
        else { UserDefaults.standard.set(now.text,forKey:Self.copyKey) }
    }
    func keepEarlier() {
        earlier = []
        if !isPreview, let installed { UserDefaults.standard.set(installed.text,forKey:Self.copyKey) }
    }
    /// Saves, backups and the engine stay where they are.
    func startFresh() {
        guard !locked else { return }
        if persistent {
            do { try Earlier.startFresh(in:Library.directory) } catch {
                problem = "Could not move everything to the Trash. \(error.localizedDescription)"
                keepEarlier()
                return
            }
            var fresh = Library()
            fresh.automatic = true
            // An older engine can still hold saves, which are copied before the next game.
            fresh.oldEngine = library.oldEngine
            if Installer.ready { fresh.engine = Installer.root.path }
            library = fresh
            loadScene()
            resetStatus()
            scanCache()
            UserDefaults.standard.removeObject(forKey:"GuideSeen")
        }
        keepEarlier()
        openGuide()
    }

    func scanCache() {
        guard persistent, !scanning, let root = library.cacheRoot else { return }
        let id = UUID()
        scanID = id
        scanning = true
        scanDate = Date()
        DispatchQueue.global(qos:.utility).async {
            let result = Result { try ShaderCache.measure(root) }
            DispatchQueue.main.async {
                guard self.scanID == id else { return }
                self.scanning = false
                switch result {
                case .success(let summary): self.cache = summary; self.cacheError = ""
                case .failure(let error): self.cache = nil; self.cacheError = error.localizedDescription
                }
            }
        }
    }
    func backupShaders() {
        guard !locked, let root = library.cacheRoot, let dest = pick(title:"Choose a local shader backup destination",folder:true) else { return }
        busy = "Verifying shader backup…"
        DispatchQueue.global(qos:.utility).async {
            let result = Result { try ShaderCache.backup(root,into:dest) }
            DispatchQueue.main.async {
                self.busy = ""
                switch result {
                case .success(let dest):
                    self.status = "Shader backup verified"
                    NSWorkspace.shared.activateFileViewerSelecting([dest])
                case .failure(let error): self.problem = error.localizedDescription
                }
            }
        }
    }
    func showShaders() {
        guard let root = library.cacheRoot else { return }
        NSWorkspace.shared.open(FileManager.default.fileExists(atPath:root.path) ? root : Library.directory)
    }
    func cleanShaders() {
        // A linked game's shaders belong to its own launcher.
        guard !locked, !isPreview, game?.linked != true, let root = library.cacheRoot, let cache, cache.files > 0,
              confirm("Clean up shaders?","\(cache.files.formatted()) shaders (\(cache.size)) are removed. " + (modernEngine
                ? "The next Play makes them all again before the game starts. That takes about 20 minutes and 4 GB."
                : "The game makes them again as you play, so it stutters at first."),button:"Clean Up"), !locked else { return }
        busy = "Cleaning up shaders…"
        DispatchQueue.global(qos:.userInitiated).async {
            // Held, so that another copy of Silvex cannot start a game meanwhile.
            let result = Result { let lease = try PlayLease(); try withExtendedLifetime(lease) { try ShaderCache.clear(root) } }
            DispatchQueue.main.async {
                self.busy = ""
                switch result {
                case .success: self.library.reloadShaders = true; self.status = "Shaders cleaned up"
                case .failure(let error): self.problem = error.localizedDescription
                }
                self.scanCache()
            }
        }
    }

    // MARK: Uninstall

    func uninstall() {
        guard !locked, !isPreview else { return }
        let alert = NSAlert()
        alert.messageText = tr("Uninstall Silvex from this Mac?")
        alert.informativeText = tr("Silvex, its engine, shaders, mods and settings go to the Trash. Your game is not touched.\n\nThen a thank-you page opens in your browser.")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = tr("Keep my saves and backups")
        alert.suppressionButton?.state = .on
        alert.addButton(withTitle:tr("Uninstall")).hasDestructiveAction = true
        alert.addButton(withTitle:tr("Cancel")).keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn, !locked else { return }
        let keep = alert.suppressionButton?.state == .on, support = Library.directory
        guard !library.games.contains(where:{ $0.path.hasPrefix(support.path + "/") }) else {
            problem = "Your game is inside Silvex's own folder. Move it out first, so that it does not go to the Trash."
            return
        }
        // An older engine keeps the saves inside itself.
        let inside = keep && !modernEngine && hasSaves ? saveFolder : nil
        let app = Bundle.main.bundleURL, id = Bundle.main.bundleIdentifier ?? "io.github.zidhuship.Silvex"
        busy = "Uninstalling…"
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { () throws -> [URL] in
                let lease = try PlayLease()
                let parents = Running.parents()
                let helpers = Running.idle(under:support,in:parents)
                guard helpers.count == Running.strays(under:support,in:parents).count else { throw Problem("The game is still closing. Wait a minute, then try again.") }
                for pid in helpers { kill(pid,SIGTERM) }
                if let inside {
                    let backups = support.appendingPathComponent("Backups",isDirectory:true)
                    try FileManager.default.createDirectory(at:backups,withIntermediateDirectories:true)
                    _ = try SaveCopy.backup(from:inside,into:backups)
                }
                let library = FileManager.default.urls(for:.libraryDirectory,in:.userDomainMask)[0]
                // From here on nothing may write the settings again.
                DispatchQueue.main.sync { self.persistent = false }
                return withExtendedLifetime(lease) { Uninstall.run(Uninstall.items(app:app,support:support,library:library,id:id,keepSaves:keep)) }
            }
            DispatchQueue.main.async {
                self.busy = ""
                switch result {
                case .success(let left) where left.isEmpty:
                    UserDefaults.standard.removePersistentDomain(forName:id)
                    Links.open(Links.goodbye)
                    NSApp.terminate(nil)
                case .success(let left): self.problem = "Could not move these to the Trash: \(left.map(\.lastPathComponent).joined(separator:", ")). Move them there in Finder."
                case .failure(let error): self.problem = error.localizedDescription
                }
            }
        }
    }
    /// A game that starts shows its log, from wherever it was started. The log stays when the game ends, to be copied.
    func followLog() { searching = false; page = .play; logOpen = true }
    func beginTracking() {
        let id = UUID()
        sessionID = id
        tracking = true
        ahead = nil
        played = nil
        benchmark = Benchmark()
        measuring = false
        testedGraphics = nil
        shaders = ShaderQueue()
        missing = false
        loading = nil
        queueDate = Date()
        launchStart = queueDate
        launchSeconds = 0
        waiting = library.waitsForQueue
        if waiting { page = .shaders }
        giveUp(id)
    }
    private func giveUp(_ id: UUID) {
        // First launch can involve a lengthy engine rebuild. Give the bridge
        // time to start, but still dismiss the panel if no readings arrive.
        DispatchQueue.main.asyncAfter(deadline:.now()+90) { [weak self] in
            guard let self, self.sessionID == id, self.tracking, self.shaders.latest == nil, self.loading == nil, self.ahead == nil,
                  self.held == .playing, Date().timeIntervalSince(self.launchStart) >= 89 else { return }
            self.missing = true
            self.waiting = false
        }
    }
    func receive(_ step: ShaderLoad) {
        guard tracking else { return }
        if step.done {
            guard loading != nil else { return }
            loading = nil
            if library.reloadShaders != nil { library.reloadShaders = nil }
            // The game itself starts now.
            launchStart = Date()
            launchSeconds = 0
            waiting = library.waitsForQueue
            giveUp(sessionID)
        } else {
            loading = step
            waiting = true
        }
    }
    var stoppable: Bool { !stopping && (installing || tracking) }
    /// For a game or a setup that no longer answers. Asks first.
    func stop() {
        guard stoppable, !isPreview else { return }
        let setup = installing
        guard setup ? confirm("Stop setup?","The next setup starts again from the beginning.",button:"Stop")
            : confirm("Stop the game?","Anything since your last save is lost. Use this when the game no longer responds.",button:"Stop") else { return }
        guard stoppable, setup == installing else { return }
        stopping = true
        // A stopped process hears nothing, not even that it should end.
        if held != .playing { Suspend.resume() }
        Running.stop()
    }
    /// Not while every shader is made before the game, nor during a benchmark, which the stop would spoil.
    var suspendable: Bool { tracking && !stopping && !isPreview && held == .playing && loading == nil && !measuring }
    var resumable: Bool { tracking && !stopping && held == .suspended }
    /// Stops the game where it is. It keeps its frame and its state in memory, and its clock where the engine can hold it.
    func suspend() {
        guard suspendable, Running.playing() > 1 else { return }
        let id = sessionID
        held = Suspend.next(held,.ask)
        clockHeld = false
        holdAnswer.value = false
        // Asks the engine to hold the game's clock, and a newer one to take its window away. One that does not know the line
        // leaves it out.
        writeLive()
        // The game gives the mouse back when it is no longer in front. Stopped while it holds it, nobody could.
        NSApp?.activate(ignoringOtherApps:true)
        // Silvex's own window says what happens meanwhile.
        page = .play
        NSApp?.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        let root = Running.playing(), answer = holdAnswer, known = engineAnswers, engine = game?.linked == true ? "" : library.engine
        DispatchQueue.global(qos:.userInitiated).async {
            // Looked up once for a session. An engine that cannot answer is not waited for.
            let answers = known ?? Suspend.answers(engine:engine)
            var asked: NSRunningApplication?
            // A stopped window keeps its last picture and answers nothing. The engine takes it off the screen and says so,
            // and the processes are stopped then. With an engine that cannot, or does not in time, macOS is asked to hide the
            // game's app, and the processes are stopped only once macOS says it is gone.
            let (stopped,window) = Suspend.answerThenStop(answers:answers,heard:{ answer.value },stop:{ Suspend.stop(root:root,byEngine:true) }) { waited in
                let app = Self.gameApp(), pid = app?.processIdentifier ?? 0
                asked = app
                return Suspend.hideThenStop(hide:app.map { app in { app.hide() } },
                                            // A new look each time: one made earlier only changes with the main thread.
                                            hidden:{ NSRunningApplication(processIdentifier:pid)?.isHidden == true },
                                            least:max(0,0.4 - waited),stop:{ Suspend.stop(root:root) })
            }
            let app = asked
            DispatchQueue.main.async {
                if self.sessionID == id { self.engineAnswers = answers }
                guard self.sessionID == id, self.tracking, !self.stopping, self.held == .suspending, let stopped else {
                    // The game ended meanwhile, is being stopped for good, or nothing could be stopped.
                    if stopped != nil { Suspend.resume() }
                    app?.unhide()
                    guard self.sessionID == id, self.held == .suspending else { return }
                    self.held = Suspend.next(self.held,.failed)
                    self.writeLive()
                    if self.tracking, !self.stopping { self.status = "The game could not be suspended" }
                    return
                }
                self.hiddenByEngine = window == nil
                self.held = Suspend.next(self.held,.stopped)
                self.heldSince = stopped.since
                self.restartWarning = Suspend.warning(Suspend.restartRisk())
                if self.sample != nil { self.sample = nil }
                self.log.note("Suspended: \(stopped.pids.count) processes stopped, the game's clock " + (self.clockHeld ? "held by the engine" : "not held by this engine")
                    + ", its window " + (window == nil ? "taken away by the engine" : (answers ? "not taken away by the engine in 2 s, and " : "")
                                         + (window == .hidden ? "hidden" : window == Suspend.Window.none ? "not found" : window == .refused ? "would not hide" : "still there after 2 s")))
            }
        }
    }
    /// Lets the game go on from the frame it was stopped at.
    func resume() {
        guard resumable else { return }
        let id = sessionID, since = heldSince ?? Date(), byEngine = hiddenByEngine
        held = Suspend.next(held,.wake)
        DispatchQueue.global(qos:.userInitiated).async {
            let count = Suspend.resume()
            // An engine that took its window away brings it back and comes forward by itself, once the line is gone.
            let front = byEngine ? nil : Self.gameApp()
            DispatchQueue.main.async {
                guard self.sessionID == id, self.tracking else { return }
                // After the processes run again, so that the engine sees the line go while its own threads run.
                self.writeLive()
                self.heldSince = nil
                // What stood still is no sign of a lost engine.
                self.queueDate = Date(); self.sampleAt = Date(); self.launchStart = Date()
                self.steadyAfter = Date().addingTimeInterval(8)
                self.log.note("Resumed after " + Suspend.length(since:since) + ": \(count) processes run again" + (byEngine ? ", its window brought back by the engine" : ""))
                // Hidden since it was suspended, also by a Silvex before this one.
                front?.unhide()
                front?.activate(options:[.activateAllWindows])
                DispatchQueue.main.asyncAfter(deadline:.now()+10) { [weak self] in
                    guard let self, self.sessionID == id, self.held == .resuming else { return }
                    self.held = Suspend.next(self.held,.late)
                }
            }
        }
    }
    func toggleSuspend() { if held == .suspended { resume() } else { suspend() } }
    /// From the key that also works inside the game. A sound says that it was heard: the game's picture only stands still.
    func pressedSuspendKey() {
        guard suspendable || resumable else { return }
        toggleSuspend()
        NSSound(named:held == .resuming ? "Pop" : "Tink")?.play()
    }
    func heardHold(_ on: Bool) { if tracking { clockHeld = on; holdAnswer.value = on } }
    /// The game's window belongs to one of Wine's processes, which macOS lists as an app.
    private nonisolated static func gameApp() -> NSRunningApplication? {
        let parents = Running.parents()
        let mine = Set(Running.family(of:Running.playing(),in:parents) + Running.strays(under:Library.directory,in:parents))
        return NSWorkspace.shared.runningApplications.first { mine.contains($0.processIdentifier) && $0.activationPolicy == .regular }
    }
    /// Skip closes the panel. While every shader is being made, it starts the game with those made so far.
    func skipWaiting() {
        if loading != nil, let root = library.cacheRoot {
            FileManager.default.createFile(atPath:root.appendingPathComponent(".skip-shaders").path,contents:nil)
        } else { waiting = false }
    }
    func receive(_ tick: ShaderTick) {
        guard tracking else { return }
        if let last = shaders.latest, last.time >= tick.time { return }
        queueDate = Date()
        if !seen, !missing, !waiting, shaders.settled, tick.left == 0 { return }
        missing = false
        shaders.receive(tick)
        if shaders.settled { waiting = false }
        else if measuring && benchmark.length == .quick { benchmark.reset() }
    }
    func clearHistory() {
        guard !locked, confirm("Clear the activity?","The list of sessions goes away. Your saves and settings stay.",button:"Clear") else { return }
        library.edit { $0.history = []; $0.playTime = nil; $0.lastPlay = nil }
    }
    func endTracking() {
        held = Suspend.next(held,.ended)
        heldSince = nil
        clockHeld = false
        holdAnswer.value = false
        engineAnswers = nil
        hiddenByEngine = false
        steadyAfter = .distantPast
        // Nothing of an ended game is left to wake.
        try? FileManager.default.removeItem(at:Suspend.file)
        steady = nil
        pacing = nil
        gpuMean = nil
        try? FileManager.default.removeItem(at:Library.live)
        loading = nil
        ahead = nil
        waiting = false
        tracking = false
        measuring = false
        testedGraphics = nil
        if var played {
            played.set = (game?.pendingProfile ?? library.graphics).title
            library.edit { $0.keep(played) }
        }
        played = nil
        shaders = ShaderQueue()
        missing = false
        scanCache()
    }
    var seen: Bool { isPreview || NSApp?.windows.contains { $0.isVisible && $0.occlusionState.contains(.visible) } == true }
    /// One reading a second from the game, and at most one small file for the engine.
    private func keepSteady(_ value: Sample) {
        guard let was = pacing else { return }
        var plan = was
        let changed = plan.read(.init(real:value.real,heat:ProcessInfo.processInfo.thermalState,free:Hardware.free(),pressed:memoryCritical,
                                       gpuTime:value.gpuTime,pressure:Hardware.pressure()))
        pacing = plan
        guard changed else { return }
        steady = plan
        writeLive()
        if plan.level != was.level { log.note("Steady play: " + plan.story) }
        if plan.memoryLow, !was.memoryLow { log.note("Memory is low" + (Hardware.free().map { ", \($0) % free" } ?? "")) }
    }
    /// Never into a linked game's session: that one follows its own settings.
    private func writeLive() {
        guard persistent, !isPreview, game?.linked != true else { return }
        // The engine holds the game's clock on this line, where it knows how. One that does not know the line leaves it out.
        try? Data(((pacing?.file ?? "") + library.graphics.live + library.options.live + Suspend.live(held)).utf8).write(to:Library.live,options:.atomic)
    }
    private func startSteady() {
        guard persistent, !isPreview else { return }
        pacing = nil
        // Nothing an earlier session left there.
        try? FileManager.default.removeItem(at:Library.live)
        writeLive()
        guard game?.linked != true, library.options.steady != .off else { return }
        let g = library.graphics
        let plan = SteadyPlay(mode:g.holdsForty && library.options.steady == .coolest ? .balanced : library.options.steady,own:.init(view:g.viewPercent,traffic:g.trafficPercent,crowds:g.crowdPercent),
                              limit:g.resolvedRate(),fills:g.fills,fanless:Hardware.fanless,scaling:g.enlarged)
        pacing = plan
        steady = plan
        writeLive()
        log.note("Steady play: " + plan.story)
    }
    /// The apps that take the most memory, asked for while the game runs.
    func freeMemory() {
        let apps = OpenApps.running()
        guard tracking, !apps.isEmpty else { status = "No other large app is open"; return }
        quitNote = ""
        appsToQuit = Set(apps.filter(\.browser).map(\.id))
        openApps = apps
    }
    /// Memory the app has finished with goes back to macOS, which on a 16 GB Mac the game needs.
    private static var eased = Date()
    private static func ease() {
        guard Date().timeIntervalSince(eased) > 10 else { return }
        eased = Date().addingTimeInterval(50)
        DispatchQueue.global(qos:.utility).async { malloc_zone_pressure_relief(nil,0) }
    }
    func refresh() {
        Self.ease()
        guard seen || !tracking || missing || shaders.latest == nil else {
            // Behind the game: only what the log needs, and nothing that draws.
            if Date().timeIntervalSince(logSaved) > 20 {
                logSaved = Date(); log.save()
                gpu = Hardware.gpu(); ram = Hardware.ram(); heat = ProcessInfo.processInfo.thermalState
            }
            return
        }
        if tracking && !missing && shaders.latest == nil {
            launchSeconds = max(0,Int(Date().timeIntervalSince(launchStart)))
        }
        // A suspended game says nothing, and is not lost.
        if held != .playing { queueDate = Date(); sampleAt = Date() }
        if tracking, shaders.latest != nil, Date().timeIntervalSince(queueDate) > 15 {
            missing = true
            if measuring { cancelMeasurement(); status = "Benchmark stopped · missing shader data" }
            shaders = ShaderQueue()
            waiting = false
        }
        if page == .shaders && Date().timeIntervalSince(scanDate) >= 30 { scanCache() }
        gpu = Hardware.gpu()
        ram = Hardware.ram()
        heat = ProcessInfo.processInfo.thermalState
        loadScene()
        if page == .play || tracking || installing { showLog() }
        if sample != nil && Date().timeIntervalSince(sampleAt) > 14 {
            sample = nil
            if measuring { measuring = false; benchmark = Benchmark(); status = "Benchmark stopped · missing FPS data" }
        }
    }
    /// The engine replaces this file while a game runs.
    func loadScene() {
        guard persistent else { return }
        let date = library.hidesScene == true ? nil :
            (try? FileManager.default.attributesOfItem(atPath:Library.scene.path)[.modificationDate]) as? Date
        guard date != sceneDate else { return }
        sceneDate = date
        scene = date == nil ? nil : (try? Data(contentsOf:Library.scene)).flatMap { NSImage(data:$0) }
    }
    func setScene(kept: Bool) {
        library.hidesScene = kept ? nil : true
        if !kept { try? FileManager.default.removeItem(at:Library.scene) }
        loadScene()
    }
    /// The included engine keeps every save in one folder. Earlier engines need the folder pointed out.
    var saveFolder: URL? {
        if modernEngine { return Library.saves }
        guard let path = game?.saves, !path.isEmpty else { return nil }
        return URL(fileURLWithPath:path)
    }
    func showSaves() {
        guard let saveFolder else { return }
        try? FileManager.default.createDirectory(at:saveFolder,withIntermediateDirectories:true)
        NSWorkspace.shared.open(saveFolder)
    }
    var hasSaves: Bool {
        guard let saveFolder else { return false }
        guard modernEngine else { return true }
        let folders = (try? FileManager.default.contentsOfDirectory(at:saveFolder,includingPropertiesForKeys:nil)) ?? []
        return folders.contains { folder in
            let files = FileManager.default.enumerator(at:folder.appendingPathComponent("saves"),includingPropertiesForKeys:[.isRegularFileKey])
            while let file = files?.nextObject() as? URL {
                if (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true { return true }
            }
            return false
        }
    }
    func pick(title:String, folder: Bool) -> URL? {
        let panel = NSOpenPanel()
        panel.title = tr(title)
        panel.message = tr(title)
        panel.canChooseDirectories = true
        panel.canChooseFiles = !folder
        panel.canCreateDirectories = folder
        panel.allowsMultipleSelection = false
        if !folder { panel.allowedContentTypes = [UTType(filenameExtension:"exe") ?? .data, .folder] }
        return panel.runModal() == .OK ? panel.url : nil
    }
    func resetStatus() {
        pendingGame = nil
        benchmark = Benchmark()
        recovery = game?.pendingProfile != nil
        requirement = nil
        verified = false
        status = ""
        scanID = UUID()
        scanning = false
        cache = nil
        cacheError = ""
        scanCache()
    }
    func select(_ game: Game) {
        guard !locked else { return }
        library.selected = game.id
        resetStatus()
    }
    func addConsoleGame() {
        guard !locked, let url = pick(title:"Choose your own game folder or its main .exe",folder:false) else { return }
        do {
            let count = library.games.count
            try library.add(url)
            if library.games.count > count, library.defaultGraphics == nil { library.automatic = true }
            resetStatus()
            page = .play
        } catch {
            problem = error.localizedDescription
        }
    }
    func addWindowsGame() {
        guard !locked, let url = pick(title:"Choose any 32-bit or 64-bit Windows .exe",folder:false) else { return }
        guard let pe = Self.resolveSupportedWindowsEXE(at:url) else {
            problem = "This file is not a supported 32-bit or 64-bit Windows .exe executable."
            return
        }
        routeWindowsEXEToBottles(pe)
    }
    /// All Windows programs registered across Bottles, paired with their parent bottle.
    var allWindowsGames: [(bottle: Bottle, program: BottleProgram)] {
        bottles.library.bottles.flatMap { bottle in bottle.programs.map { (bottle, $0) } }
    }
    func openWindowsGame(_ program: BottleProgram, in bottle: Bottle) {
        bottles.selectBottle(bottle.id)
        page = .bottles
    }
    func add() {
        guard !locked, let url = pick(title:"Choose your own game folder or its main .exe",folder:false) else { return }
        do {
            let count = library.games.count
            try library.add(url)
            // Silvex chooses for a new game, unless the player already set up graphics of their own.
            if library.games.count > count, library.defaultGraphics == nil { library.automatic = true }
            resetStatus()
            page = .play
        } catch let originalError {
            // Fall back to Bottles for any valid 32-bit or 64-bit Windows .exe supported by our WoW64 engine.
            if let pe = Self.resolveSupportedWindowsEXE(at:url) {
                routeWindowsEXEToBottles(pe)
                return
            }
            problem = originalError.localizedDescription
        }
    }
    private static func resolveSupportedWindowsEXE(at selection: URL) -> GameFile.WindowsPE? {
        let resolved = selection.resolvingSymlinksInPath().standardizedFileURL
        if (try? resolved.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true {
            let exes = ((try? FileManager.default.contentsOfDirectory(at:resolved,includingPropertiesForKeys:[.isSymbolicLinkKey],options:[.skipsHiddenFiles])) ?? [])
                .filter { $0.pathExtension.lowercased() == "exe" }
            let valid = exes.compactMap { try? GameFile.inspectWindowsPE($0) }
            return valid.count == 1 ? valid[0] : nil
        }
        return try? GameFile.inspectWindowsPE(resolved)
    }
    private func routeWindowsEXEToBottles(_ pe: GameFile.WindowsPE) {
        bottles.refresh()
        guard let engine = bottles.engines.first(where:{ $0.isBuiltInSilvex }) ?? bottles.engines.first else {
            problem = "Finish Setup to install the Silvex engine before adding this Windows .exe."
            return
        }
        let targetBottle: Bottle
        if let existing = bottles.selectedBottle ?? bottles.library.bottles.first {
            targetBottle = existing
        } else {
            let renderer: BottleRenderer = engine.availableRenderers.contains(.d3dmetal) ? .d3dmetal : (engine.availableRenderers.first ?? .wined3d)
            do {
                let created = try BottleRunner.createBottle(name:"Windows Apps",engine:engine,renderer:renderer,sync:.msync,root:bottles.root)
                bottles.library.bottles.append(created)
                bottles.library.selectedID = created.id
                bottles.save()
                targetBottle = created
            } catch {
                problem = error.localizedDescription
                return
            }
        }
        let programName = pe.url.deletingPathExtension().lastPathComponent
        if !targetBottle.programs.contains(where:{ $0.path == pe.url.path }) {
            bottles.addProgram(pe.url,to:targetBottle.id)
        }
        bottles.selectBottle(targetBottle.id)
        if guide != nil {
            guide = nil
            if !isPreview {
                UserDefaults.standard.set(true,forKey:"GuideSeen")
                UserDefaults.standard.removeObject(forKey:"GuideStep")
            }
        }
        page = .bottles
        bottles.notice = "Added \(programName.isEmpty ? pe.url.lastPathComponent : programName) (\(pe.archLabel)) to \(targetBottle.name)."
    }
    /// Silvex plays only with the engine it comes with. A folder chosen in an earlier version is let go of:
    /// it stays as it is, and the saves in it are copied once, before the next game.
    func useIncluded() {
        guard persistent, packed, !library.engine.isEmpty, Self.isOwn(library.engine) else { return }
        library.oldEngine = library.engine
        library.engine = Installer.ready ? Installer.root.path : ""
    }
    /// An update gives the engine's folder its new name. This finds it again, also after an update that was cut short.
    func followEngine() {
        Installer.look()
        let was = Installer.named.standardizedFileURL.path
        guard !library.engine.isEmpty, URL(fileURLWithPath:library.engine).standardizedFileURL.path == was,
              !FileManager.default.fileExists(atPath:was), FileManager.default.fileExists(atPath:Installer.renamed.path) else { return }
        library.engine = Installer.renamed.path
    }
    func useEngine(_ root: URL) {
        library.engine = root.path
        requirement = nil
        toolkit = nil
        confirmed.removeAll()
        approvedFiles.removeAll()
        resetStatus()
    }
    func confirm(_ title:String, _ details:String, button:String) -> Bool {
        let alert = NSAlert()
        alert.messageText = tr(title)
        alert.informativeText = tr(details)
        alert.addButton(withTitle:tr(button))
        alert.addButton(withTitle:tr("Cancel")).keyEquivalent = "\u{1b}"
        return alert.runModal() == .alertFirstButtonReturn
    }
    /// Always asks in English, so that nobody ends up in a language they cannot read.
    func choose(_ next: Language) {
        guard next != language else { return }
        let alert = NSAlert()
        alert.messageText = "Change the language to \(next.englishName)?"
        alert.informativeText = "Silvex will use \(next == .english ? next.name : "\(next.name) (\(next.englishName))") right away. You can change it back here at any time."
        alert.addButton(withTitle:"Change Language")
        alert.addButton(withTitle:"Cancel").keyEquivalent = "\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn { language = next }
    }
    func setAskBeforePlay(_ ask: Bool) {
        guard !locked, let game, game.linked else { return }
        do {
            let key = ask ? nil : try game.linkedPlayKey()
            confirmed.remove(game.id)
            library.edit { $0.directPlayKey = key }
        } catch { problem = error.localizedDescription }
    }
    func needsPlayPrompt(_ game: Game) -> Bool {
        !confirmed.contains(game.id) && !game.directPlay
    }
    func remove() {
        guard !locked, let game, !game.linked,
              confirm("Remove \(game.name) from Silvex?", "Your game files and saves will stay on disk.", button:"Remove") else { return }
        library.removeCurrent()
        resetStatus()
    }
    func rename() {
        guard !locked, let game else { return }
        let field = NSTextField(string:game.name)
        field.frame.size = CGSize(width:280,height:24)
        let alert = NSAlert()
        alert.accessoryView = field
        alert.messageText = tr("Game title")
        alert.window.initialFirstResponder = field
        alert.addButton(withTitle:tr("Save"))
        alert.addButton(withTitle:tr("Cancel")).keyEquivalent = "\u{1b}"
        if alert.runModal() == .alertFirstButtonReturn {
            let name = String(field.stringValue.trimmingCharacters(in:.whitespacesAndNewlines).prefix(65))
            if !name.isEmpty { library.edit { $0.name = name } }
        }
    }
    func chooseSaves() {
        guard !locked, game != nil, let url = pick(title:"Choose only the folder containing your saves",folder:true) else { return }
        library.edit { $0.saves = url.resolvingSymlinksInPath().path; $0.automaticBackup = nil }
    }
    func backup() {
        guard !locked, game != nil, let source = saveFolder else { return }
        guard hasSaves else { problem = NothingToBackUp().localizedDescription; return }
        guard let dest = pick(title:"Choose a backup destination outside your saves",folder:true) else { return }
        busy = "Backing up saves…"
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try SaveCopy.backup(from:source,into:dest) }
            DispatchQueue.main.async {
                self.busy = ""
                switch result {
                case .success(let url):
                    self.status = "Backup verified"
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                case .failure(let error): self.problem = error.localizedDescription
                }
            }
        }
    }
    enum AppsAnswer { case cancel, play, quit }
    /// True when the player has to answer first.
    private func askAboutApps(_ approved: GameFile?) -> Bool {
        guard library.options.appWarning != false else { return false }
        let apps = OpenApps.running()
        guard !apps.isEmpty else { return false }
        heldApproval = approved
        quitNote = ""
        appsToQuit = Set(apps.filter(\.browser).map(\.id))
        openApps = apps
        return true
    }
    func closeApps(_ answer: AppsAnswer) {
        guard !quitting, !openApps.isEmpty else { return }
        let approved = heldApproval
        func done(play: Bool) {
            quitting = false
            openApps = []
            appsToQuit = []
            heldApproval = nil
            // The panel has to be gone before launch can ask anything else.
            if play, !isPreview, !tracking { DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { self.launch(approved:approved,asked:true) } }
        }
        guard answer == .quit else { done(play:answer == .play); return }
        let chosen = openApps.filter { appsToQuit.contains($0.id) }
        guard !isPreview, !chosen.isEmpty else { done(play:true); return }
        quitting = true
        quitNote = "Closing \(chosen.map(\.name).joined(separator:", "))…"
        OpenApps.quit(chosen)
        func wait(_ turns: Int) {
            let left = OpenApps.stillOpen(chosen)
            if left.isEmpty { done(play:true); return }
            guard turns > 0 else {
                quitting = false
                openApps = openApps.filter { app in !chosen.contains(app) || left.contains(app) }
                appsToQuit = Set(left.map(\.id))
                quitNote = "\(left.map(\.name).joined(separator:", ")) \(left.count == 1 ? "is" : "are") still open. Finish there, then try again, or play anyway."
                return
            }
            DispatchQueue.main.asyncAfter(deadline:.now()+0.5) { wait(turns-1) }
        }
        wait(20)
    }
    /// After a game or a check of the setup, however it ended.
    private func sessionEnded(_ result: Result<Void,Error>, check: Bool, began: Date, withMods: Bool) {
        let started = tracking
        if !check { mods.endGame(); keepAfterGame(began) }
        if started { endTracking() }
        busy = ""
        sample = nil
        let stopped = stopping
        stopping = false
        if !check {
            if case .failure(let error) = result { log.finish(stopped ? "Stopped by the player" : "Failed: \(error.localizedDescription)") } else { log.finish("Session ended") }
            showLog()
        }
        if stopped, started {
            // The player's choice, not a failure of these graphics.
            library.endProfile(success:false)
            status = "Session ended"
            return
        }
        switch result {
        case .success:
            if !check { library.endProfile(success:true) }
            verified = true
            status = check ? "Setup checked" : "Session ended"
        case .failure(let error):
            if started {
                recovery = game?.previous != nil
                library.endProfile(success:false)
            }
            verified = false
            status = "Check your setup"
            let files = game.map { GameFile.Contents(beside:URL(fileURLWithPath:$0.path)) }
            problemLog = Report.text(error.localizedDescription,lines:(files.map { [$0.summary] } ?? []) + ((error as? Problem)?.lines ?? []),game:game?.path)
            problem = tr(error.localizedDescription) + (files.flatMap(\.problem).map { "\n\n" + tr($0) } ?? "") + (withMods ? "\n\n" + tr("Mods were on. Turn them off in Mods and play again, to see whether one of them is the cause.") : "")
        }
    }
    /// When Silvex starts: the game an earlier Silvex left suspended is this one's running game again, still suspended, with
    /// Resume and Stop. What it says is read on from the file it writes to.
    private func adoptSuspended() {
        switch Suspend.left() {
        case .nothing: return
        case .gone:
            // Not a failure of these graphics.
            library.endProfile(success:false)
            recovery = false
            status = "The suspended game is gone. It does not outlast a restart of the Mac."
        case .held(let record,let stopped):
            guard let root = record.root, let lease = try? PlayLease() else { return }
            recovery = false
            beginTracking()
            waiting = false
            page = .play
            busy = "Engine running"
            Running.begin(root.pid)
            logPlay(); startSteady()
            if stopped {
                hiddenByEngine = record.byEngine == true
                held = Suspend.next(held,.found)
                heldSince = record.since
                restartWarning = Suspend.warning(Suspend.restartRisk())
                writeLive()
                log.note("Found suspended since " + record.since.formatted(date:.abbreviated,time:.shortened) + ": \(record.pids.count) processes"
                    + (hiddenByEngine ? ", its window taken away by the engine" : ""))
            } else {
                try? FileManager.default.removeItem(at:Suspend.file)
                log.note("Found running: something else let the suspended game go on")
            }
            let began = Date(), withMods = activeMods != nil
            let size = ((try? FileManager.default.attributesOfItem(atPath:Session.kept.path))?[.size] as? NSNumber)?.uint64Value ?? 0
            DispatchQueue.global(qos:.userInitiated).async {
                withExtendedLifetime(lease) {
                    Session.adopt(from:size,alive:{ Suspend.same(root) },output:{ line in
                        self.log.add(line)
                        if let on = Suspend.heard(line) { DispatchQueue.main.async { self.heardHold(on) } }
                        if withMods, line.contains("mods: ") { DispatchQueue.main.async { self.mods.heard(line) } }
                    },queue:{ tick in
                        DispatchQueue.main.async { self.receive(tick) }
                    }) { value in
                        DispatchQueue.main.async { self.handleSample(value) }
                    }
                }
                Running.end()
                Running.sweep(since:Date(timeIntervalSince1970:root.started - 1))
                DispatchQueue.main.async { self.sessionEnded(.success(()),check:false,began:began,withMods:withMods) }
            }
        }
    }
    /// Before Silvex quits while a game is suspended: the game stays as it is, and what was played so far is written down.
    func leaveSuspended() {
        guard held == .suspended else { return }
        if var played {
            played.set = (game?.pendingProfile ?? library.graphics).title
            library.edit { $0.keep(played) }
        }
        played = nil
        log.note("Silvex quits. The game stays suspended" + (restartWarning.map { ". " + $0 } ?? ""))
        log.save()
    }
    func launch(check: Bool = false, approved: GameFile? = nil, asked: Bool = false) {
        guard !locked else { return }
        if !check && game == nil { add(); return }
        if needsEngine || needsMetalUpdate || timingRequired || unfinishedEngine {
            let stepsLeft = needsEngine ? absent?.isEmpty != true : requirement != nil
            if check || stepsLeft { page = .setup } else { install(play:true) }
            return
        }
        if !check, !asked, askAboutApps(approved) { return }
        do {
            let job = try Job.make(library,check:check,mods:activeMods)
            if !check, let game, !game.linked {
                let file = try GameFile.inspect(URL(fileURLWithPath:game.path))
                if approved == file { approvedFiles[game.id] = file; confirmed.insert(game.id) }
                if approvedFiles[game.id] != file { confirmed.remove(game.id) }
                approvedFiles[game.id] = file
            }
            if !check, let game, needsPlayPrompt(game) {
                let warning = game.linked
                    ? "Silvex cannot verify the source of these game files. This linked launcher limits file access and keeps the game offline. Your Mac stays connected. Continue only if you trust the game."
                    : "Only run compatible files you own and trust. The engine runs local scripts. Wine can access your files.\n\n\(game.path)"
                guard confirm("Play \(game.name)?",warning,button:"Play") else { return }
                confirmed.insert(game.id)
            }
            let lease = check ? nil : try PlayLease()
            let backupGame = check ? nil : game.flatMap { $0.automaticBackup == true ? $0 : nil }
            let saves = saveFolder
            if !check {
                if recovery, let last = game?.previous, last != library.graphics,
                   confirm("Restore last working graphics?", "The previous session did not finish normally. Restore your last successful profile or cancel to review it.",button:"Restore") {
                    restoreProfile()
                    page = .graphics
                    return
                } else if recovery, game?.previous != nil, game?.previous != library.graphics {
                    recovery = false
                    page = .graphics
                    return
                }
                recovery = false
                if backupGame == nil { library.beginProfile(); beginTracking() }
            }
            if !check { followLog(); logPlay(); startSteady(); mods.beginGame(); SaveFiles.repair(Library.saves) }
            let began = Date()
            let withMods = !check && activeMods != nil
            busy = check ? "Checking setup…" : "Engine running"
            if backupGame != nil { busy = "Backing up saves…" }
            sample = nil
            status = ""
            DispatchQueue.global(qos:.userInitiated).async {
                let result = withExtendedLifetime(lease) { Result {
                    if let backupGame {
                        // A copy that cannot be made is worth a message, but never keeps the player out of the game.
                        let failure: Error?
                        do { _ = try SaveCopy.automatic(backupGame,source:saves); failure = nil } catch { failure = error }
                        DispatchQueue.main.async {
                            if let failure, !self.warnedBackup {
                                self.warnedBackup = true
                                self.problem = "The game is starting, but your saves were not backed up first. \(failure.localizedDescription)"
                            }
                            self.busy = "Engine running"
                            self.library.beginProfile()
                            self.beginTracking()
                        }
                    }
                    try Session.run(job,kept:check ? nil : Session.kept,output:{ line in
                        guard !check else { return }
                        self.log.add(line)
                        if let on = Suspend.heard(line) { DispatchQueue.main.async { self.heardHold(on) } }
                        if withMods, line.contains("mods: ") { DispatchQueue.main.async { self.mods.heard(line) } }
                        if let step = ShaderLoad.ahead(line) { DispatchQueue.main.async { self.receive(ahead:step) } }
                    },queue:{ tick in
                        DispatchQueue.main.async { self.receive(tick) }
                    },load:{ step in
                        DispatchQueue.main.async { self.receive(step) }
                    }) { value in
                        DispatchQueue.main.async { self.handleSample(value) }
                    }
                } }
                DispatchQueue.main.async { self.sessionEnded(result,check:check,began:began,withMods:withMods) }
            }
        } catch {
            if !check { logPlay(); log.finish("Not started: \(error.localizedDescription)"); showLog() }
            problem = error.localizedDescription
        }
    }
}
