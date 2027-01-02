// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation
import CryptoKit

/// One mod the player added. Its files are in `ModLibrary.on` while it is on, and in a folder of its own while it is off.
struct Mod: Codable, Identifiable, Equatable {
    enum Seen: String, Codable { case loaded, failed }
    var id = UUID()
    var name: String
    var version: String?
    /// Relative paths. The first one is the plugin the engine loads.
    var files: [String]
    var plugins: [String]
    var enabled = true
    var needsHost = false
    /// What the engine said about it in the last game.
    var last: Seen?
    /// What the player added: an archive, a folder or a single plugin. Nil for a mod added before Silvex kept it.
    var source: String?
    /// The folder there that the mod's files were copied from. Nil when they came out of an archive.
    var origin: String?
    /// What those files were when they were copied, to see later that the player put newer ones in their place.
    var stamp: String?
    var settings: [String] { files.filter { ["ini","cfg","toml"].contains(($0 as NSString).pathExtension.lowercased()) } }
}

/// The mods folder. The game's own folder is never changed: the engine is told to load plugins from here.
struct ModLibrary {
    static let host = "vicehook.dll"
    static let kinds: Set<String> = ["dll","asi"]
    /// What replaces files inside the game. Silvex leaves the game as it is, so these cannot be used.
    static let replacements: Set<String> = ["rpf","oiv","ytd","yft","ydr","ymap","ytyp","ybn","ycd","awc"]
    /// Loaders and graphics add-ons for Windows. The engine loads plugins itself, and has no Direct3D for the others to change.
    static let loaders: Set<String> = ["dinput8.dll","version.dll","winmm.dll","xinput1_4.dll","xinput1_3.dll","xinput9_1_0.dll","dsound.dll"]
    static let graphics: Set<String> = ["dxgi.dll","d3d12.dll","d3d11.dll","d3d9.dll","reshade64.dll","reshade.dll","opengl32.dll"]
    static let most: Int64 = 2_000_000_000
    private struct List: Codable { var on = true; var mods = [Mod]() }

    let root: URL
    private var list = List()
    var mods: [Mod] { list.mods }
    /// The switch for all mods.
    var isOn: Bool { list.on }
    var on: URL { root.appendingPathComponent("On",isDirectory:true) }
    private func off(_ mod: Mod) -> URL { root.appendingPathComponent("Off/" + mod.id.uuidString,isDirectory:true) }
    private var hostOff: URL { root.appendingPathComponent("Off/ViceHook.dll") }
    private var hostOn: URL { on.appendingPathComponent("ViceHook.dll") }
    private var file: URL { root.appendingPathComponent("Mods.json") }
    func folder(_ mod: Mod) -> URL { mod.enabled ? on : off(mod) }

    init(_ root: URL = Library.directory.appendingPathComponent("Mods",isDirectory:true)) {
        self.root = root
        if let data = try? Data(contentsOf:file), let saved = try? JSONDecoder().decode(List.self,from:data) { list = saved }
    }
    private func save() throws {
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        try JSONEncoder().encode(list).write(to:file,options:.atomic)
    }
    private func there(_ url: URL) -> Bool { FileManager.default.fileExists(atPath:url.path) }
    var hostVersion: String? { [hostOn,hostOff].first(where:there).flatMap { Self.version(of:$0) } }
    var hasHost: Bool { there(hostOn) || there(hostOff) }
    func lacksHost(_ mod: Mod) -> Bool { mod.needsHost && !hasHost }
    /// The folder the next game loads from, or nil when there is nothing to load.
    var active: URL? { list.on && list.mods.contains { $0.enabled && !lacksHost($0) } ? on : nil }

    // MARK: Changing the list

    mutating func turn(_ all: Bool) throws { list.on = all; try save() }
    mutating func set(_ id: UUID,enabled: Bool) throws {
        guard let i = list.mods.firstIndex(where:{ $0.id == id }), list.mods[i].enabled != enabled else { return }
        var mod = list.mods[i]
        if enabled { try check(mod.files,not:id) }
        let from = folder(mod)
        mod.enabled = enabled
        try move(mod.files,from:from,to:folder(mod))
        list.mods[i] = mod
        if enabled { try? FileManager.default.removeItem(at:from) }
        try settle()
    }
    mutating func remove(_ id: UUID) throws {
        guard let i = list.mods.firstIndex(where:{ $0.id == id }) else { return }
        let mod = list.mods[i], fm = FileManager.default
        for name in mod.files { let url = folder(mod).appendingPathComponent(name); if there(url) { try fm.removeItem(at:url) } }
        tidy(mod.files,in:folder(mod))
        try? fm.removeItem(at:off(mod))
        list.mods.remove(at:i)
        try settle()
    }
    /// What the engine wrote while it loaded them.
    mutating func heard(_ line: String) {
        let failed = line.contains("mods: LoadLibraryW failed")
        guard failed || line.contains("mods: loaded") || line.contains("mods: deferred .asi") else { return }
        let text = line.lowercased()
        for i in list.mods.indices where list.mods[i].enabled {
            // The path ends at a space, a quote or the line's end, so Boat.dll is not found in BigBoat.dll.
            if list.mods[i].plugins.contains(where:{ text.range(of:#"[\\/]"# + NSRegularExpression.escapedPattern(for:$0.lowercased()) + #"(?=["\s]|$)"#,options:.regularExpression) != nil }) {
                list.mods[i].last = failed ? .failed : list.mods[i].last == .failed ? .failed : .loaded
            }
        }
    }
    mutating func beginGame() { for i in list.mods.indices { list.mods[i].last = nil } }
    func endGame() { try? save() }

    private func move(_ files: [String],from: URL,to: URL) throws {
        let fm = FileManager.default
        var moved = [String]()
        do {
            for name in files {
                let a = from.appendingPathComponent(name), b = to.appendingPathComponent(name)
                guard there(a) else { continue }
                try fm.createDirectory(at:b.deletingLastPathComponent(),withIntermediateDirectories:true)
                try fm.moveItem(at:a,to:b)
                moved.append(name)
            }
        } catch {
            // All of it or nothing.
            for name in moved { try? fm.moveItem(at:to.appendingPathComponent(name),to:from.appendingPathComponent(name)) }
            throw error
        }
        tidy(files,in:from)
    }
    /// Empty folders a mod leaves behind.
    private func tidy(_ files: [String],in folder: URL) {
        for name in Set(files.map { ($0 as NSString).deletingLastPathComponent }).sorted(by:{ $0.count > $1.count }) where !name.isEmpty {
            rmdir(folder.appendingPathComponent(name).path)
        }
    }
    /// ViceHook is there exactly while a mod that is on needs it.
    private func settle() throws {
        let fm = FileManager.default
        let wanted = list.mods.contains { $0.enabled && $0.needsHost }
        let (from,to) = wanted ? (hostOff,hostOn) : (hostOn,hostOff)
        if there(from) {
            try fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
            if there(to) { try fm.removeItem(at:from) } else { try fm.moveItem(at:from,to:to) }
        }
        try save()
    }
    /// Two mods that are on may not bring a file of the same name.
    private func check(_ files: [String],not id: UUID?) throws {
        let names = Set(files.map { $0.lowercased() })
        for other in list.mods where other.enabled && other.id != id {
            if let same = other.files.first(where:{ names.contains($0.lowercased()) }) {
                throw Problem("\(other.name) already brings a file named \(same). Turn that mod off first.")
            }
        }
    }

    // MARK: Where a mod came from

    /// Whether the place a mod was added from now holds something else than was copied.
    enum Fresh: Equatable { case unknown, same, newer, gone }
    /// One value for the files a mod was copied from: their names and contents. The player's settings are not in it.
    static func stamp(_ files: [String],in folder: URL) -> String? {
        var hash = SHA256()
        for name in files.sorted() {
            guard let data = try? Data(contentsOf:folder.appendingPathComponent(name),options:.mappedIfSafe) else { return nil }
            hash.update(data:Data(name.utf8)); hash.update(data:Data([0])); hash.update(data:data)
        }
        return hash.finalize().map { String(format:"%02x",$0) }.joined()
    }
    private static func counted(_ mod: Mod) -> [String] { let own = Set(mod.settings); return mod.files.filter { !own.contains($0) } }
    private static func now(_ mod: Mod) -> String? {
        guard let source = mod.source else { return nil }
        if let origin = mod.origin { return stamp(counted(mod),in:URL(fileURLWithPath:origin,isDirectory:true)) }
        let file = URL(fileURLWithPath:source)
        return stamp([file.lastPathComponent],in:file.deletingLastPathComponent())
    }
    /// Reads the files, so not for the main thread with large mods.
    func fresh(_ mod: Mod) -> Fresh {
        guard mod.source != nil, let stamp = mod.stamp else { return .unknown }
        guard let now = Self.now(mod) else { return .gone }
        return now == stamp ? .same : .newer
    }
    /// The mods whose place holds newer files.
    func stale() -> [UUID] { list.mods.filter { fresh($0) == .newer }.map(\.id) }
    /// Adds again, from where each came, the mods whose files there changed. Settings stay, as with any update.
    @discardableResult mutating func refresh() throws -> [String] {
        var sources = [String](), names = [String]()
        for mod in list.mods where fresh(mod) == .newer { if let source = mod.source, !sources.contains(source) { sources.append(source) } }
        for source in sources { names += try add(URL(fileURLWithPath:source)) }
        return names
    }

    // MARK: Adding

    /// Adds what is in a .zip, .7z or .rar, a folder, or a single .dll or .asi. Returns the names, for the message.
    @discardableResult mutating func add(_ url: URL) throws -> [String] {
        let fm = FileManager.default
        let scratch = root.appendingPathComponent(".adding " + UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:scratch,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:scratch) }
        var isFolder: ObjCBool = false
        guard fm.fileExists(atPath:url.path,isDirectory:&isFolder) else { throw Problem("The file is no longer there.") }
        let kind = url.pathExtension.lowercased()
        var source = url, single = false
        if !isFolder.boolValue {
            if Self.kinds.contains(kind) { source = url.deletingLastPathComponent(); single = true }
            else if ["zip","7z","rar"].contains(kind) { source = scratch.appendingPathComponent("files"); try Self.unpack(url,to:source) }
            else if Self.replacements.contains(kind) { throw Problem(Self.replaces) }
            else { throw Problem("Choose a .zip, .7z or .rar, a folder, or a .dll or .asi file.") }
        }
        let found = try Self.find(in:source,only:single ? url.lastPathComponent : nil)
        for plugin in found.plugins + (found.host.map { [$0] } ?? []) { try Self.checkProgram(source.appendingPathComponent(plugin)) }
        if let host = found.host { try keepHost(source.appendingPathComponent(host)) }
        guard !found.plugins.isEmpty else { try settle(); return ["ViceHook"] }
        // One mod for each folder with plugins. Paths start at that folder, as the mod's own files expect.
        let groups = Dictionary(grouping:found.plugins) { ($0 as NSString).deletingLastPathComponent }
        let names = found.plugins.map { ($0 as NSString).lastPathComponent.lowercased() }
        guard Set(names).count == names.count else { throw Problem("This download has more than one version of the same mod. Unpack it, then add the folder of the one you want.") }
        var added = [String]()
        for (base,plugins) in groups.sorted(by:{ $0.key < $1.key }) {
            let from = base.isEmpty ? source : source.appendingPathComponent(base)
            let others = groups.keys.filter { $0 != base && (base.isEmpty || $0.hasPrefix(base + "/")) }
            let files = found.files.filter { file in
                (base.isEmpty || file.hasPrefix(base + "/")) && !others.contains { file.hasPrefix($0 + "/") } && file != found.host
            }.map { base.isEmpty ? $0 : String($0.dropFirst(base.count+1)) }
            let own = plugins.map { ($0 as NSString).lastPathComponent }.sorted()
            var needs = false
            for name in own where Self.mentionsHost(from.appendingPathComponent(name)) { needs = true }
            var mod = Mod(name:Self.title(own[0]),version:Self.version(of:from.appendingPathComponent(own[0])),
                          files:own + files.filter { !own.contains($0) }.sorted(),plugins:own,needsHost:needs)
            // Where it came from, and what was there: a folder or a plugin is read again later, an archive as one file.
            let packed = !isFolder.boolValue && !single
            mod.source = url.standardizedFileURL.path
            mod.origin = packed ? nil : from.standardizedFileURL.path
            mod.stamp = packed ? Self.stamp([url.lastPathComponent],in:url.deletingLastPathComponent()) : Self.stamp(Self.counted(mod),in:from)
            try place(mod,from:from)
            added.append(mod.name)
        }
        try settle()
        return added
    }
    private mutating func place(_ new: Mod,from: URL) throws {
        let fm = FileManager.default
        // The same plugin again is an update. The player's settings stay.
        let index = list.mods.firstIndex { !Set($0.plugins.map { $0.lowercased() }).isDisjoint(with:new.plugins.map { $0.lowercased() }) }
        var mod = new
        if let index { mod.id = list.mods[index].id; mod.enabled = list.mods[index].enabled }
        if mod.enabled { try check(mod.files,not:mod.id) }
        let target = folder(mod)
        let settings = Set((index.map { list.mods[$0].settings } ?? []).map { $0.lowercased() })
        if let index {
            for name in list.mods[index].files where !settings.contains(name.lowercased()) {
                let url = target.appendingPathComponent(name)
                if there(url) { try fm.removeItem(at:url) }
            }
        }
        for name in mod.files {
            let to = target.appendingPathComponent(name)
            if settings.contains(name.lowercased()), there(to) { continue }
            try fm.createDirectory(at:to.deletingLastPathComponent(),withIntermediateDirectories:true)
            if there(to) { try fm.removeItem(at:to) }
            try fm.copyItem(at:from.appendingPathComponent(name),to:to)
            removexattr(to.path,"com.apple.quarantine",0)
            try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:to.path)
        }
        if let index { list.mods[index] = mod } else { list.mods.append(mod) }
    }
    /// The newest ViceHook stays, whichever mod brought it.
    private func keepHost(_ url: URL) throws {
        let fm = FileManager.default
        let place = there(hostOn) ? hostOn : hostOff
        if there(place) {
            guard let new = Self.version(of:url), Self.isNewer(new,than:Self.version(of:place) ?? "0") else { return }
            try fm.removeItem(at:place)
        }
        try fm.createDirectory(at:place.deletingLastPathComponent(),withIntermediateDirectories:true)
        try fm.copyItem(at:url,to:place)
        removexattr(place.path,"com.apple.quarantine",0)
    }

    // MARK: Reading a download

    static let replaces = "This mod replaces files inside the game. Silvex never changes your game, so it can only use mods that come as a .dll or .asi plugin."
    struct Found { var plugins = [String](); var host: String?; var files = [String]() }
    static func find(in root: URL,only: String? = nil) throws -> Found {
        var all = [String]()
        if let only {
            // A single plugin, with the settings file beside it that has its name.
            let stem = (only as NSString).deletingPathExtension
            all = [only] + ["ini","cfg","toml"].map { stem + "." + $0 }.filter { FileManager.default.fileExists(atPath:root.appendingPathComponent($0).path) }
        } else {
            guard let walk = FileManager.default.enumerator(atPath:root.resolvingSymlinksInPath().path) else { throw Problem("Could not read this folder.") }
            var size: Int64 = 0
            while let path = walk.nextObject() as? String {
                let kind = walk.fileAttributes?[.type] as? FileAttributeType
                guard kind != .typeSymbolicLink else { throw Problem("This download has links to other files in it, so it was not added.") }
                guard kind == .typeRegular else { continue }
                size += (walk.fileAttributes?[.size] as? NSNumber)?.int64Value ?? 0
                all.append(path)
                guard size <= most, all.count <= 5000 else { throw Problem("This is too large for a mod. Choose its own folder.") }
            }
            all = all.filter { path in !path.split(separator:"/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" } }
        }
        func name(_ path: String) -> String { (path as NSString).lastPathComponent.lowercased() }
        func kind(_ path: String) -> String { (path as NSString).pathExtension.lowercased() }
        let programs = all.filter { kinds.contains(kind($0)) }
        var found = Found()
        found.host = programs.first { name($0) == host }
        found.plugins = programs.filter { name($0) != host && !loaders.contains(name($0)) && !graphics.contains(name($0)) }.sorted()
        // Reading matter, other programs and archives stay out of the folder the engine loads from.
        found.files = all.filter { path in
            let plain = name(path)
            return !["md","pdf","html","htm","url","exe","bat","cmd","ps1","vbs","msi","sh","command","pdb","lib","zip","7z","rar"].contains(kind(path))
                && !loaders.contains(plain) && !graphics.contains(plain) && plain != host
                && !(kind(path) == "txt" && ["read","licen","notice","change","credit","install","sha256"].contains(where:plain.hasPrefix)) && !plain.hasPrefix("license")
        }
        if found.plugins.isEmpty && found.host == nil {
            if programs.contains(where:{ graphics.contains(name($0)) }) { throw Problem("This mod changes Windows graphics. Silvex draws with Metal, so it would do nothing here.") }
            if all.contains(where:{ replacements.contains(kind($0)) }) { throw Problem(replaces) }
            if programs.contains(where:{ loaders.contains(name($0)) }) { throw Problem("This is a loader for mods. Silvex loads them by itself, so you only need the mod.") }
            if all.contains(where:{ ["zip","7z","rar"].contains(kind($0)) }) { throw Problem("There is another archive inside this one. Unpack it, then add the one with the mod.") }
            throw Problem("There is no .dll or .asi plugin in here, so there is nothing Silvex can load.")
        }
        return found
    }
    private static func tar(_ arguments: [String]) throws -> String {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/bsdtar")
        task.arguments = arguments
        task.environment = ["LANG":"en_US.UTF-8","PATH":"/usr/bin:/bin"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        task.standardInput = FileHandle.nullDevice
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw Problem("Could not unpack this file. It may be damaged or have a password.") }
        return String(decoding:data,as:UTF8.self)
    }
    /// Looks at the list first: nothing may leave the folder, be a link, or grow past the limit.
    static func unpack(_ archive: URL,to folder: URL) throws {
        for name in try tar(["-tf",archive.path]).split(separator:"\n") {
            let parts = name.replacingOccurrences(of:"\\",with:"/").split(separator:"/",omittingEmptySubsequences:false)
            guard !name.hasPrefix("/"), !name.hasPrefix("\\"), !parts.contains("..") else { throw Problem("This download tries to write outside its own folder, so it was not added.") }
        }
        var size: Int64 = 0, count = 0
        for line in try tar(["-tvf",archive.path]).split(separator:"\n") {
            guard line.hasPrefix("-") || line.hasPrefix("d") else { throw Problem("This download has links to other files in it, so it was not added.") }
            let fields = line.split(separator:" ",maxSplits:5,omittingEmptySubsequences:true)
            if fields.count > 4 { size += Int64(fields[4]) ?? 0 }
            count += 1
            guard size <= most, count <= 5000 else { throw Problem("This is too large for a mod. Choose its own folder.") }
        }
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        _ = try tar(["-xf",archive.path,"-C",folder.path,"--no-same-owner","--no-same-permissions"])
    }
    /// A Windows program for 64-bit processors, which is what the game is.
    static func checkProgram(_ url: URL) throws {
        let name = url.lastPathComponent
        let handle = try FileHandle(forReadingFrom:url)
        defer { try? handle.close() }
        let head = try handle.read(upToCount:4096) ?? Data()
        func number(_ at: Int,_ bytes: Int) -> Int? {
            guard at >= 0, at + bytes <= head.count else { return nil }
            return (0..<bytes).reduce(0) { $0 | Int(head[head.startIndex+at+$1]) << (8*$1) }
        }
        guard number(0,2) == 0x5A4D, let start = number(0x3C,4), number(start,4) == 0x4550, let machine = number(start+4,2) else {
            throw Problem("\(name) is not a Windows plugin.")
        }
        guard machine == 0x8664 else { throw Problem("\(name) is made for another kind of processor. The game needs 64-bit plugins.") }
    }
    private static func bytes(_ url: URL) -> Data? { try? Data(contentsOf:url,options:.mappedIfSafe) }
    static func mentionsHost(_ url: URL) -> Bool {
        guard let data = bytes(url) else { return false }
        return ["ViceHook.dll","vicehook.dll","VICEHOOK.dll"].contains { data.range(of:Data($0.utf8)) != nil || data.range(of:$0.data(using:.utf16LittleEndian)!) != nil }
    }
    /// The number in the file's own version block.
    static func version(of url: URL) -> String? {
        guard let data = bytes(url), let at = data.range(of:Data([0xBD,0x04,0xEF,0xFE])), at.lowerBound + 16 <= data.endIndex else { return nil }
        func half(_ offset: Int) -> Int { Int(data[at.lowerBound+offset]) | Int(data[at.lowerBound+offset+1]) << 8 }
        var parts = [half(10),half(8),half(14),half(12)]
        while parts.count > 2, parts.last == 0 { parts.removeLast() }
        return parts == [0,0] ? nil : parts.map(String.init).joined(separator:".")
    }
    static func isNewer(_ a: String,than b: String) -> Bool {
        let x = a.split(separator:".").map { Int($0) ?? 0 }, y = b.split(separator:".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count,y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }
    /// BoatOverhaul.dll is Boat Overhaul.
    static func title(_ file: String) -> String {
        let stem = (file as NSString).deletingPathExtension.replacingOccurrences(of:"[_-]+",with:" ",options:.regularExpression)
        let words = stem.replacingOccurrences(of:"(?<=[a-z0-9])(?=[A-Z])",with:" ",options:.regularExpression).trimmingCharacters(in:.whitespaces)
        return words.isEmpty ? file : words
    }
}
