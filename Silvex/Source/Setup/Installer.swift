// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import UniformTypeIdentifiers

// A header check catches common selection errors. The engine must still load the title.
struct GameFile: Equatable {
    struct WindowsPE: Equatable {
        let url: URL
        let machine: UInt16
        let is64Bit: Bool
        var archLabel: String { is64Bit ? "64-bit x86_64" : "32-bit x86" }
    }

    let url: URL
    let size: Int
    let modified: Date
    let inode: UInt64

    /// Accepts any valid local 32-bit (`i386`, `PE32`) or 64-bit (`x86_64`, `PE32+`) Windows `.exe` executable.
    static func inspectWindowsPE(_ file: URL) throws -> WindowsPE {
        let url = file.resolvingSymlinksInPath().standardizedFileURL
        guard url.pathExtension.lowercased() == "exe", !url.path.contains("\n"),
              !url.path.hasPrefix(Library.directory.path + "/") else {
            throw Problem("Choose a local .exe outside Silvex from a game or app you own.")
        }
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
        let invalid = Problem("This file is not a supported 32-bit or 64-bit Windows .exe executable.")
        guard info.isRegularFile == true, let size = info.fileSize, size >= 64 else { throw invalid }
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        guard let dos = try handle.read(upToCount:64), dos.count == 64, dos.starts(with:[77,90]) else { throw invalid }
        let offset = dos[60..<64].reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard offset >= 64, offset <= size - 26 else { throw invalid }
        try handle.seek(toOffset:UInt64(offset))
        guard let pe = try handle.read(upToCount:26), pe.count == 26,
              pe.starts(with:[80,69,0,0]) else { throw invalid }
        let machine = UInt16(pe[4]) | (UInt16(pe[5]) << 8)
        let characteristics = UInt16(pe[22]) | (UInt16(pe[23]) << 8)
        let magic = UInt16(pe[24]) | (UInt16(pe[25]) << 8)
        // Must be an executable image (0x0002) and not a DLL (0x2000).
        guard characteristics & 0x0002 != 0, characteristics & 0x2000 == 0 else { throw invalid }
        if machine == 0x8664 && magic == 0x020b {
            return WindowsPE(url:url,machine:machine,is64Bit:true)
        }
        if machine == 0x014c && magic == 0x010b {
            return WindowsPE(url:url,machine:machine,is64Bit:false)
        }
        throw invalid
    }

    /// Takes the game's folder, the folder around it, or any program in it, and finds the game itself.
    static func choose(_ selection: URL) throws -> GameFile {
        let chosen = selection.resolvingSymlinksInPath().standardizedFileURL
        if try chosen.resourceValues(forKeys:[.isDirectoryKey]).isDirectory == true {
            let here = programs(in:chosen)
            if here.count == 1, let file = try? inspect(here[0]) { return file }
            let fits = matches(around:chosen,above:!here.isEmpty)
            if fits.count == 1 { return fits[0] }
            if here.count == 1 { return try inspect(here[0]) }
            throw Problem(fits.count > 1 ? "There is more than one game here. Open the folder of the one you want and select its main .exe."
                          : here.isEmpty ? "The game was not found in this folder. Choose the extracted folder that has the main .exe and the .rpf files."
                          : "This folder contains several programs. Open it and select the main game .exe.")
        }
        do { return try inspect(chosen) } catch {
            // Often a launcher or an installer was picked, and the game is in the same folder or the one beside it.
            guard chosen.pathExtension.lowercased() == "exe" else { throw error }
            let fits = matches(around:chosen.deletingLastPathComponent(),above:true)
            if fits.count == 1 { return fits[0] }
            throw error
        }
    }
    private static func list(_ dir: URL) -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:[.isSymbolicLinkKey,.isDirectoryKey],options:[.skipsHiddenFiles,.skipsPackageDescendants])) ?? []
    }
    private static func programs(in dir: URL) -> [URL] {
        list(dir).filter { $0.pathExtension.lowercased() == "exe" && (try? $0.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) == false }
    }
    private static func folders(in dir: URL) -> [URL] {
        list(dir).filter {
            let kind = try? $0.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey])
            return kind?.isDirectory == true && kind?.isSymbolicLink == false && $0.pathExtension.lowercased() != "app"
        }
    }
    /// Games in a folder and two levels below it. With `above`, also in the folders beside it, unless
    /// those are the player's own Downloads, Desktop and the like.
    private static func matches(around dir: URL, above: Bool) -> [GameFile] {
        var places = [dir]
        let inside = folders(in:dir)
        places += inside + inside.prefix(50).flatMap(folders)
        let parent = dir.deletingLastPathComponent().standardizedFileURL
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
        let shared = [home.path,"/","/Users","/Volumes","/Applications"] + ["Downloads","Desktop","Documents","Movies","Music","Pictures","Library"].map { home.appendingPathComponent($0).path }
        if above, !shared.contains(parent.path), !shared.contains(dir.path) { places += [parent] + folders(in:parent) }
        var seen = Set<String>()
        return places.prefix(400).filter { seen.insert($0.path).inserted }.flatMap(programs).compactMap { try? inspect($0) }
    }

    static func inspect(_ file: URL) throws -> GameFile {
        let url = file.standardizedFileURL
        guard url.pathExtension.lowercased() == "exe", !url.path.contains("\n"),
              url.resolvingSymlinksInPath().path == url.path,
              !url.path.hasPrefix(Library.directory.path + "/") else {
            throw Problem("Choose a local .exe outside Silvex from a game you own.")
        }
        let info = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey,.contentModificationDateKey])
        let invalid = Problem("Choose the original 64-bit x86 game executable. This file has an unsupported or incomplete header.")
        guard info.isRegularFile == true, let size = info.fileSize, size >= 64,
              let modified = info.contentModificationDate else { throw invalid }
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        guard let dos = try handle.read(upToCount:64), dos.count == 64, dos.starts(with:[77,90]) else { throw invalid }
        let offset = dos[60..<64].reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard offset >= 64, offset <= size - 84 else { throw invalid }
        try handle.seek(toOffset:UInt64(offset))
        guard let pe = try handle.read(upToCount:84), pe.count == 84,
              pe.starts(with:[80,69,0,0,0x64,0x86]), pe[22] & 2 != 0, pe[23] & 0x20 == 0,
              pe[24] == 0x0b, pe[25] == 2 else { throw invalid }
        // The engine reads fixed title locations (see hooks.rs in its game crate).
        // Check the PE SizeOfImage, which can differ substantially from the file size.
        let imageSize = pe[80..<84].reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard imageSize >= 0x513_F308 else {
            throw Problem("\u{201C}\(url.lastPathComponent)\u{201D} is not the game itself. It may be a launcher or an installer, or a version of the game that Silvex does not support. Choose the large .exe that is in the same folder as the .rpf files.")
        }
        // Asking for Windows' own graphics and windows, it is a program for a PC, however large it is.
        let asks = imports(handle,header:offset)
        if !asks.isDisjoint(with:["d3d12.dll","dxgi.dll","user32.dll","gdi32.dll"]), !asks.contains(where:{ $0.hasPrefix("d3d12_x") }) {
            throw Problem("\u{201C}\(url.lastPathComponent)\u{201D} is a program for Windows PCs, not the game itself. Choose the large .exe that is in the same folder as the .rpf files.")
        }
        let folder = url.deletingLastPathComponent()
        let absent = missing(beside:url,imports:asks)
        guard absent.isEmpty else { throw Problem(incomplete(absent.joined(separator:", "))) }
        let archive = folder.appendingPathComponent("appdata0.rpf")
        // A game with .rpf archives cannot start without this one.
        if (try? FileManager.default.contentsOfDirectory(atPath:folder.path))?.contains(where:{ $0.lowercased().hasSuffix(".rpf") }) == true {
            guard (try? archive.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true,
                  archive.resolvingSymlinksInPath().path == archive.path else {
                throw Problem("The startup file appdata0.rpf must be beside the game executable. Select the complete extracted game folder.")
            }
            let data = try FileHandle(forReadingFrom:archive)
            defer { try? data.close() }
            guard try data.read(upToCount:4) == Data("9FPR".utf8) else {
                throw Problem("The appdata0.rpf header is invalid. Check the files from your original game package.")
            }
        }
        let attrs = try FileManager.default.attributesOfItem(atPath:url.path)
        return GameFile(url:url,size:size,modified:modified,inode:(attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0)
    }

    static func incomplete(_ names: String) -> String {
        "The game folder is incomplete. These files are missing beside the .exe: \(names)\n\nKeep the .exe in its original folder with all the other game files. If you moved it, put it back and choose it there. Otherwise extract or copy the whole game again."
    }
    /// The game folder against the list of files that comes with the game itself. It only informs: a game that runs is never stopped by it.
    struct Contents {
        var listed = 0, absent = [String](), damaged = [String](), bytes: Int64 = 0
        init(beside program: URL) {
            let folder = program.deletingLastPathComponent(), fm = FileManager.default
            let lists = ((try? fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)) ?? []).filter {
                $0.lastPathComponent.lowercased().hasPrefix("layout_") && $0.pathExtension.lowercased() == "xml" }
            // With two lists it is not known which one this copy follows.
            guard lists.count == 1, let text = try? String(contentsOf:lists[0],encoding:.utf8),
                  let entry = try? NSRegularExpression(pattern:#"<FileGroup\b[^>]*?\bDestinationPath="([^"]*)"[^>]*?\bInclude="([^"]*)""#) else { return }
            var seen = Set<String>()
            for match in entry.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
                guard let place = Range(match.range(at:1),in:text), let name = Range(match.range(at:2),in:text) else { continue }
                let path = (text[place] + "/" + text[name]).split(whereSeparator:{ $0 == "\\" || $0 == "/" }).joined(separator:"/")
                guard !path.isEmpty, !path.contains("*"), !path.split(separator:"/").contains(".."), seen.insert(path.lowercased()).inserted else { continue }
                listed += 1
                let file = folder.appendingPathComponent(path), kind = file.pathExtension.lowercased()
                guard let size = (try? fm.attributesOfItem(atPath:file.path))?[.size] as? NSNumber else { absent.append(path); continue }
                bytes += size.int64Value
                // Both kinds of archive start with their own four letters. A copy that was cut short often starts with zeros.
                let mark = ["rpf":"9FPR","ttpf":"RDS5"][kind]
                if let mark, let handle = try? FileHandle(forReadingFrom:file) {
                    defer { try? handle.close() }
                    if (try? handle.read(upToCount:4)) != Data(mark.utf8) { damaged.append(path) }
                }
            }
        }
        var summary: String {
            if listed == 0 { return "Game files: no list of them in the folder" }
            func some(_ names: [String]) -> String { names.prefix(12).joined(separator:", ") + (names.count > 12 ? " and \(names.count-12) more" : "") }
            return "Game files: \(listed-absent.count) of \(listed) listed, \(bytes) bytes"
                + (absent.isEmpty ? "" : ". Missing: " + some(absent)) + (damaged.isEmpty ? "" : ". Damaged: " + some(damaged))
        }
        var problem: String? {
            let count = absent.count + damaged.count
            return count == 0 ? nil : "The game folder is not complete: \(count) of its files are missing or damaged. Copy or install the whole game again from your own original."
        }
    }
    /// The game's own libraries, which the engine cannot replace. Only those this program asks for count.
    private static let own = ["XboxBvhBuilder.dll","libHttpClient.GDK.dll","Bink2Scarlett.dll"]
    static func missing(beside program: URL, imports: Set<String>) -> [String] {
        let wanted = own.filter { imports.contains($0.lowercased()) }
        guard !wanted.isEmpty, let names = try? FileManager.default.contentsOfDirectory(atPath:program.deletingLastPathComponent().path) else { return [] }
        let there = Set(names.map { $0.lowercased() })
        return wanted.filter { !there.contains($0.lowercased()) }
    }
    /// The libraries a 64-bit Windows program loads, in lower case. Empty if its table cannot be read, which proves nothing.
    static func imports(_ file: FileHandle, header: Int) -> Set<String> {
        func read(_ at: Int, _ count: Int) -> [UInt8]? {
            guard at >= 0, (try? file.seek(toOffset:UInt64(at))) != nil, let data = try? file.read(upToCount:count) else { return nil }
            return Array(data)
        }
        func number(_ bytes: [UInt8], _ at: Int, _ size: Int = 4) -> Int { bytes[at..<at+size].reversed().reduce(0) { ($0 << 8) | Int($1) } }
        guard let top = read(header,24), top.count == 24, let options = read(header+24,128), options.count == 128 else { return [] }
        let count = number(top,6,2), start = header+24+number(top,20,2), table = number(options,120)
        guard (1...96).contains(count), table > 0, let sections = read(start,count*40), sections.count == count*40 else { return [] }
        func place(_ address: Int) -> Int? {
            for i in 0..<count {
                let base = number(sections,i*40+12), size = number(sections,i*40+16)
                if address >= base, address < base+size { return address-base+number(sections,i*40+20) }
            }
            return nil
        }
        guard let first = place(table), let entries = read(first,256*20) else { return [] }
        var result = Set<String>()
        for i in 0..<entries.count/20 {
            let name = number(entries,i*20+12)
            guard name > 0 else { break }
            if let at = place(name), let text = read(at,128) { result.insert(String(decoding:text.prefix { $0 != 0 },as:UTF8.self).lowercased()) }
        }
        return result
    }
}

enum Requirement: String, CaseIterable {
    case tools, rosetta, brew, toolkit
    var name: String {
        switch self {
        case .tools: return "Apple's Command Line Tools"
        case .rosetta: return "Rosetta"
        case .brew: return "Homebrew"
        case .toolkit: return "Apple's Game Porting Toolkit"
        }
    }
    var help: String {
        switch self {
        case .tools: return "Click Install, then follow Apple's window."
        case .rosetta: return "Copies Apple's install command. Paste it into Terminal and press Return."
        case .brew: return "Download the .pkg file from the page that opens, then run it."
        case .toolkit: return "Sign in to Apple, download the .dmg, then choose it here."
        }
    }
    var title: String {
        switch self {
        case .brew: return "Install Homebrew"
        case .tools: return "Install Command Line Tools"
        case .rosetta: return "Install Rosetta"
        case .toolkit: return "Select Apple’s Game Porting Toolkit"
        }
    }
    var link: String {
        switch self {
        case .brew: return "https://github.com/Homebrew/brew/releases/latest"
        case .rosetta: return "https://support.apple.com/en-us/102527"
        case .toolkit: return "https://developer.apple.com/download/all/?q=game%20porting%20toolkit"
        case .tools: return "https://developer.apple.com/xcode/resources/"
        }
    }
}

/// The ready-built engine inside the app, as described by Engine.txt.
struct PackedEngine: Equatable {
    let version: String
    let macOS: OperatingSystemVersion
    static func == (a: PackedEngine, b: PackedEngine) -> Bool { a.version == b.version }

    init?(_ text: String) {
        var facts = [Substring:Substring]()
        for line in text.split(separator:"\n") {
            let pair = line.split(separator:"=",maxSplits:1)
            if pair.count == 2 { facts[pair[0]] = pair[1] }
        }
        let numbers = (facts["macos"] ?? "").split(separator:".").compactMap { Int($0) }
        guard let version = facts["version"], numbers.count == 2, facts["sha256"]?.count == 64 else { return nil }
        self.version = String(version)
        macOS = OperatingSystemVersion(majorVersion:numbers[0],minorVersion:numbers[1],patchVersion:0)
    }
    /// Nil when this copy of Silvex has no engine, or this macOS is too old for it.
    static func fitting(bundle: URL = Job.resources) -> PackedEngine? {
        guard let text = try? String(contentsOf:bundle.appendingPathComponent("Engine.txt"),encoding:.utf8),
              let engine = PackedEngine(text), ProcessInfo.processInfo.isOperatingSystemAtLeast(engine.macOS),
              FileManager.default.fileExists(atPath:bundle.appendingPathComponent("Engine.tar.xz").path) else { return nil }
        return engine
    }
    /// Nil as well when an engine was built on this Mac.
    static func usable(bundle: URL = Job.resources, root: URL = Installer.root) -> PackedEngine? {
        let fm = FileManager.default
        guard let engine = fitting(bundle:bundle),
              !fm.fileExists(atPath:root.path) || fm.fileExists(atPath:root.appendingPathComponent(".silvex-prebuilt").path)
        else { return nil }
        return engine
    }
}

enum Installer {
    /// The engine Silvex built or unpacked before 1.1. It stays as it is when the new one is installed.
    static let previous = Library.directory.appendingPathComponent("Engines/\(EngineName.folderBefore)-1.2",isDirectory:true)
    /// The included engine's folder, and the one it had before it was renamed.
    static let renamed = Library.directory.appendingPathComponent("Engines/\(EngineName.folder)-1.3",isDirectory:true)
    static let named = Library.directory.appendingPathComponent("Engines/\(EngineName.folderBefore)-1.3",isDirectory:true)
    /// Where the setup script of this Mac puts the engine: engine.zsh unpacks the included one, and install.zsh
    /// builds the earlier one from source where macOS is too old for that. Both name the same folders as here.
    private(set) static var root = folder()
    static func look() { root = folder() }
    static func folder(bundle: URL = Job.resources, base: URL = Library.directory) -> URL {
        let fm = FileManager.default
        let both = [EngineName.folder,EngineName.folderBefore].map { base.appendingPathComponent("Engines/\($0)-1.3",isDirectory:true) }
        let new = both.first { fm.fileExists(atPath:$0.path) } ?? both[0]
        guard PackedEngine.fitting(bundle:bundle) != nil,
              [".silvex-prebuilt",".silvex-ready"].contains(where:{ fm.fileExists(atPath:new.appendingPathComponent($0).path) }) || !fm.fileExists(atPath:new.path)
        else { return base.appendingPathComponent("Engines/\(EngineName.folderBefore)-1.2",isDirectory:true) }
        return new
    }
    /// What a finished setup leaves in the engine folder and this one does not have.
    static func unfinished(at folder: URL) -> [String] {
        let fm = FileManager.default
        var left = [".silvex-ready",".silvex-metal-ir",".silvex-timing",".silvex-audio",".silvex-smooth"]
            .filter { !fm.fileExists(atPath:folder.appendingPathComponent($0).path) }
        if !hasBridge(at:folder) { left.append("target/metal/x86_64-unix/\(EngineName.file)_metal.so") }
        if !hasSteadyUpdate(at:folder) { left.append(".silvex-steady") }
        return left
    }
    /// Apple's files can come from the earlier engine, so an update asks for no download.
    static var inherits: Bool {
        root != previous && FileManager.default.fileExists(atPath:previous.appendingPathComponent("target/wine-cx/lib/external/D3DMetal.framework").path)
    }
    static var ready: Bool { FileManager.default.fileExists(atPath:root.appendingPathComponent(".silvex-ready").path) }
    /// Whether the engine's built program names this setting, and so knows it. About 18 MB to look through, so not on the
    /// main thread.
    static func knows(_ word: String, engine: String) -> Bool {
        [EngineName.file,EngineName.fileBefore].contains { name in
            (try? Data(contentsOf:URL(fileURLWithPath:engine + "/target/x86_64-pc-windows-gnullvm/release/\(name).exe"),options:.mappedIfSafe))?
                .range(of:Data(word.utf8)) != nil
        }
    }
    static func hasBridge(at folder: URL) -> Bool {
        [EngineName.file,EngineName.fileBefore].contains { FileManager.default.fileExists(atPath:folder.appendingPathComponent("target/metal/x86_64-unix/\($0)_metal.so").path) }
    }
    static func hasMetalUpdate(at folder: URL) -> Bool {
        FileManager.default.fileExists(atPath:folder.appendingPathComponent(".silvex-metal-ir").path) && hasBridge(at:folder)
    }
    static func hasAudioUpdate(at folder: URL) -> Bool {
        FileManager.default.fileExists(atPath:folder.appendingPathComponent(".silvex-audio").path)
    }
    static func hasSmoothUpdate(at folder: URL) -> Bool {
        FileManager.default.fileExists(atPath:folder.appendingPathComponent(".silvex-smooth").path)
    }
    /// Steadier frames, for engines built from source. The ready-built engine has its own version number.
    static func hasSteadyUpdate(at folder: URL) -> Bool {
        ["steady","prebuilt"].contains { FileManager.default.fileExists(atPath:folder.appendingPathComponent(".silvex-"+$0).path) }
    }
    static func passes(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath:tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    static func job(toolkit: URL?, bundle: URL = Job.resources) throws -> Job {
        let script = bundle.appendingPathComponent(PackedEngine.usable(bundle:bundle) != nil ? "engine.zsh" : "install.zsh")
        guard FileManager.default.fileExists(atPath:script.path) else { throw Problem("Reinstall Silvex to restore the setup script.") }
        return Job(script:script,arguments:[],environment:toolkit.map { ["GPTK_DMG":$0.path] } ?? [:])
    }
    static func steps(packed: Bool) -> [Requirement] { packed ? [.rosetta,.toolkit] : Requirement.allCases }
    /// The same tests engine.zsh and install.zsh make, so a finished checklist means setup can start.
    static func missing(toolkit: URL?, packed: Bool) -> Set<Requirement> {
        let fm = FileManager.default
        var result = Set<Requirement>()
        if !packed && !passes("/usr/bin/xcode-select",["-p"]) { result.insert(.tools) }
        if !passes("/usr/bin/arch",["-x86_64","/usr/bin/true"]) { result.insert(.rosetta) }
        if !packed && !fm.isExecutableFile(atPath:"/opt/homebrew/bin/brew") { result.insert(.brew) }
        let added = fm.fileExists(atPath:root.appendingPathComponent(packed ? "target/wine-cx/.apple-added" : "target/wine-cx/lib/external/D3DMetal.framework").path)
        if !added && !(packed && inherits) && !(toolkit.map { fm.fileExists(atPath:$0.path) } ?? false) { result.insert(.toolkit) }
        return result
    }
    static func percent(_ line: String) -> Int? {
        guard line.hasPrefix("SX_PERCENT "), let value = Int(line.dropFirst(11)), (0...100).contains(value) else { return nil }
        return value
    }
    static func stage(_ line: String) -> String? {
        if line.hasPrefix("SX_STEP ") {
            let label = String(line.dropFirst(8))
            let allowed = ["Checking this Mac", "Downloading the engine", "Applying controls and graphics patches",
                           "Verifying the engine source", "Updating controller and performance support",
                           "Updating the Metal shader cache", "Adding frame timing support", "Adding smooth audio support", "Adding 60 Hz frame generation", "Updating the engine source", "Installing build tools", "Checking the finished build"] + SetupPhase.packedSteps.map(\.step)
            return allowed.contains(label) ? label : nil
        }
        if line.contains("building the x86_64 libraries") { return "Building libraries" }
        if line.contains("setting up Rust") { return "Preparing Rust" }
        if line.contains("building CrossOver Wine") { return "Building Wine" }
        if line.contains("rebuilding Wine") { return "Updating Wine" }
        if line.contains("adding D3DMetal") || line.contains("D3DMetal already added") { return "Preparing Apple graphics" }
        if line.contains("building \(EngineName.folderBefore)") { return "Building the engine" }
        if line.contains("building the Metal bridge") { return "Building the Metal bridge" }
        return nil
    }
}

extension Store {
    func openRequirement(_ item: Requirement) {
        guard !locked else { return }
        if item == .tools {
            let process = Process()
            process.executableURL = URL(fileURLWithPath:"/usr/bin/xcode-select")
            process.arguments = ["--install"]
            do { try process.run() } catch { problem = error.localizedDescription }
        } else if item == .rosetta {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("softwareupdate --install-rosetta",forType:.string)
            NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Terminal.app"))
        } else if let link = URL(string:item.link) { NSWorkspace.shared.open(link) }
    }
    func chooseToolkit() {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.message = tr("Choose the Game Porting Toolkit .dmg downloaded from Apple.")
        panel.allowedContentTypes = [UTType(filenameExtension:"dmg") ?? .diskImage]
        panel.directoryURL = FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
        guard panel.runModal() == .OK, let url = panel.url else { return }
        toolkit = url
        status = "Toolkit selected"
        checkSteps()
    }
    /// Looks for the tools setup needs, away from the main thread.
    func checkSteps() {
        guard !isPreview, needsEngine, !locked else { return }
        let selected = toolkit
        DispatchQueue.global(qos:.userInitiated).async {
            let packed = PackedEngine.usable() != nil
            let found = Installer.missing(toolkit:selected,packed:packed)
            DispatchQueue.main.async {
                guard self.toolkit == selected else { return }
                if self.packed != packed { self.packed = packed }
                if self.absent != found { self.absent = found }
                if packed, found.isEmpty, self.page == .setup, self.needsEngine, !self.locked, !self.startedByItself {
                    self.startedByItself = true
                    self.install(play:false,asked:true)
                }
            }
        }
    }
    func install(play: Bool, asked: Bool = false) {
        guard !locked, game?.linked != true else { return }
        let packed = PackedEngine.usable() != nil
        let space = packed ? 2 : 15
        if !Installer.ready, let capacity = try? FileManager.default.homeDirectoryForCurrentUser
            .resourceValues(forKeys:[.volumeAvailableCapacityKey]).volumeAvailableCapacity,
            capacity < space * 1_073_741_824 {
            problem = "The engine needs \(space) GB available. Your home drive has \(diskSpace)."
            return
        }
        do {
            let job = try Installer.job(toolkit:toolkit)
            let selected = play ? game : nil
            let original = try selected.map { try GameFile.inspect(URL(fileURLWithPath:$0.path)) }
            let detail = packed ? (engineUpdate != nil ? "Silvex replaces the engine files with the newer build it came with. Your games, saves and finished shaders stay in place. This takes about a minute." : managed ? "Silvex puts the engine files back. Your games and saves stay in place." : outdated ? "Silvex unpacks its new engine beside the one you have, and copies your saves to it. The old engine and its saves stay where they are. This takes about a minute and 2 GB." : "Silvex unpacks the engine that came with it and adds Apple's graphics from your toolkit. This takes about a minute and 2 GB.") : managed ? "Verify the managed source and rebuild the engine in place. Setup can install missing tools. Your game folder, Wine prefix and saves stay in place." : "Silvex downloads the engine's source, installs build tools with Homebrew and Rust, and builds Wine in a separate folder. Allow about an hour and 15 GB free. Apple may ask you to sign in for the toolkit."
            let notice = selected.map { "\n\nAfter setup, Wine will run the following file and can access your files. Continue only if you own and trust this game.\n\n" + $0.path } ?? ""
            let title = packed ? (engineUpdate != nil ? "Update the engine?" : managed ? "Repair the engine?" : outdated ? "Update the engine?" : play ? "Install the engine and play?" : "Install the engine?") : needsMetalUpdate ? "Update the engine for shader loading?" : needsPerformanceUpdate ? "Update the engine for frame timing?" : needsAudioUpdate ? "Update the engine for smoother audio?" : needsSmoothUpdate ? "Update the engine for 60 Hz frame generation?" : needsSteadyUpdate ? "Update the engine for steadier frames?" : (play ? "Download the engine and play?" : managed ? "Set up the engine?" : "Download the engine?")
            let action = packed ? (engineUpdate != nil ? "Update" : managed ? "Repair" : outdated ? "Update" : play ? "Install & Play" : "Install") : needsMetalUpdate || needsPerformanceUpdate || needsAudioUpdate || needsSmoothUpdate || needsSteadyUpdate ? (play ? "Update & Play" : "Update Engine") : (play ? "Download & Play" : managed ? "Install" : "Download")
            guard asked || confirm(title,detail+notice,button:action) else { return }
            let lease = try PlayLease()
            page = .setup
            busy = packed ? "Installing the engine…" : "Setting up the engine…"
            installing = true
            logSetup()
            pendingGame = selected?.id
            autoPlay = play
            requirement = nil
            setupProgress = SetupProgress(packed:packed)
            let runID = UUID()
            setupID = runID
            showSetupPanel = false
            let monitor = SetupMonitor(root:packed ? Installer.renamed : Installer.root,packed:packed) { [weak self] snapshot in
                DispatchQueue.main.async {
                    guard let self, self.installing, self.setupID == runID else { return }
                    self.setupProgress = snapshot
                }
            }
            verified = false
            status = ""
            setupFailure = nil
            DispatchQueue.global(qos:.userInitiated).async {
                let result = withExtendedLifetime(lease) { Result {
                    try Session.run(job,setup:true,output:{ line in
                        self.log.add(line)
                        if line.hasPrefix("SX_ACTION "), let item = Requirement(rawValue:String(line.dropFirst(10))) {
                            DispatchQueue.main.async { self.requirement = item }
                        } else if let percent = Installer.percent(line) {
                            monitor.record(percent:percent)
                        } else if let stage = Installer.stage(line) {
                            monitor.record(stage)
                        }
                    }) { _ in }
                    let left = Installer.unfinished(at:Installer.folder())
                    guard left.isEmpty else {
                        let names = left.map { ($0 as NSString).lastPathComponent.replacingOccurrences(of:"\(EngineName.file)_",with:"") }.joined(separator:", ")
                        throw Problem("Setup ran to the end, but parts of the engine are missing: \(names)")
                    }
                } }
                monitor.stop()
                DispatchQueue.main.async {
                    guard self.setupID == runID else { return }
                    self.followEngine()
                    self.showSetupPanel = false
                    self.busy = ""
                    self.installing = false
                    let stopped = self.stopping
                    self.stopping = false
                    defer { self.autoPlay = false }
                    if case .failure(let error) = result { self.log.finish(stopped ? "Stopped by the player" : "Failed: \(error.localizedDescription)") } else { self.log.finish("Engine ready") }
                    self.showLog()
                    switch result {
                    case .failure(let error):
                        self.status = "Setup paused"
                        let step = self.setupProgress.title
                        let reason = "Setup stopped at: \(step)\n\n\(error.localizedDescription)"
                        let log = Report.text(reason,lines:(error as? Problem)?.lines ?? [])
                        self.setupFailure = Failure(reason:error.localizedDescription,log:log)
                        self.checkSteps()
                        if self.requirement == nil && !stopped {
                            if self.toolkit != nil { self.requirement = .toolkit }
                        }
                        self.problemLog = log
                        self.problem = reason
                    case .success:
                        self.useEngine(Installer.root)
                        self.verified = true
                        self.status = "Engine ready"
                        self.page = .play
                        guard self.autoPlay, let selected, let original else { return }
                        guard self.game?.id == selected.id, self.game?.path == selected.path,
                              (try? GameFile.inspect(original.url)) == original else {
                            self.problem = "Game selection changed during setup. Select your game again."
                            return
                        }
                        self.launch(approved:original)
                    }
                }
            }
        } catch { problem = error.localizedDescription }
    }
}
