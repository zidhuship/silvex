// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What an earlier install of Silvex left on this Mac.
enum Earlier: String, CaseIterable, Identifiable {
    case settings, saves, shaders, engine
    var id: String { rawValue }

    /// One copy of the app: a new copy is another folder, even with the same version in it.
    struct Copy: Equatable {
        let build: Int
        let folder: UInt64
        init(build: Int, folder: UInt64) { self.build = build; self.folder = folder }
        init?(_ text: String?) {
            let parts = text?.split(separator:" ") ?? []
            guard parts.count == 2, let build = Int(parts[0]), let folder = UInt64(parts[1]) else { return nil }
            self.init(build:build,folder:folder)
        }
        init?(app: URL, build: String) {
            guard let build = Int(build),
                  let folder = (try? FileManager.default.attributesOfItem(atPath:app.path))?[.systemFileNumber] as? UInt64 else { return nil }
            self.init(build:build,folder:folder)
        }
        var text: String { "\(build) \(folder)" }
    }
    /// Asks once when files are there and nobody said what to do with them yet, and after a reinstall.
    /// A newer version is an ordinary update, which keeps everything without a question.
    static func asks(last: Copy?, now: Copy, found: Bool) -> Bool {
        guard found else { return false }
        guard let last else { return true }
        return last.folder != now.folder && now.build <= last.build
    }
    /// Only looks. `support` is Silvex's own folder in Application Support.
    static func find(in support: URL) -> [Earlier] {
        let fm = FileManager.default
        func hasFile(_ name: String, where wanted: (URL) -> Bool = { _ in true }) -> Bool {
            let files = fm.enumerator(at:support.appendingPathComponent(name),includingPropertiesForKeys:[.isRegularFileKey],options:[.skipsHiddenFiles])
            while let file = files?.nextObject() as? URL {
                if (try? file.resourceValues(forKeys:[.isRegularFileKey]).isRegularFile) == true, wanted(file) { return true }
            }
            return false
        }
        func hasFolder(_ name: String) -> Bool {
            let items = (try? fm.contentsOfDirectory(at:support.appendingPathComponent(name),includingPropertiesForKeys:[.isDirectoryKey],options:[.skipsHiddenFiles])) ?? []
            return items.contains { (try? $0.resourceValues(forKeys:[.isDirectoryKey]).isDirectory) == true }
        }
        return allCases.filter {
            switch $0 {
            case .settings: return fm.fileExists(atPath:support.appendingPathComponent("Library.json").path)
            case .saves: return hasFile("Saves") { $0.pathComponents.contains("saves") }
            case .shaders: return hasFile("MetalCache")
            case .engine: return hasFolder("Engines")
            }
        }
    }
    /// All that Start Fresh takes away, and only to the Trash. Saves, backups and the engine are never in this list.
    static let fresh = ["Library.json","Last scene.jpg","MetalCache"]
    static func startFresh(in support: URL, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at:$0,resultingItemURL:nil) }) throws {
        for name in fresh {
            let item = support.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath:item.path) { try trash(item) }
        }
    }
}
