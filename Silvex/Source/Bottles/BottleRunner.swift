// SPDX-License-Identifier: GPL-3.0-or-later
// Isolated Wine prefix lifecycle, engine switching/rollback, and launch builder for General Windows Bottles.
import Foundation

struct BottleLaunchSpec {
    let executable: URL
    let arguments: [String]
    let environment: [String: String]
    let workingDirectory: URL
}

enum BottleRunner {
    static func prefixesDir(root: URL = BottleLibrary.defaultRoot) -> URL {
        root.appendingPathComponent("Prefixes", isDirectory: true)
    }

    static func prefixURL(for bottle: Bottle, root: URL = BottleLibrary.defaultRoot) -> URL {
        prefixesDir(root: root).appendingPathComponent(bottle.id.uuidString, isDirectory: true)
    }

    static func createBottle(
        name: String,
        engine: InstalledBottleEngine,
        renderer: BottleRenderer,
        sync: BottleSync = .msync,
        root: URL = BottleLibrary.defaultRoot
    ) throws -> Bottle {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Problem("Enter a name for the bottle.") }
        guard renderer.availability(in: engine) != .notShipped else {
            throw Problem("\(renderer.name) is not available in engine \(engine.displayName).")
        }
        let bottle = Bottle(name: trimmed, engineID: engine.id, renderer: renderer, sync: sync)
        let prefix = prefixURL(for: bottle, root: root)
        let fm = FileManager.default
        try fm.createDirectory(at: prefix, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try writeBottleRecord(bottle, root: root)
        return bottle
    }

    static func writeBottleRecord(_ bottle: Bottle, root: URL = BottleLibrary.defaultRoot) throws {
        let prefix = prefixURL(for: bottle, root: root)
        try FileManager.default.createDirectory(at: prefix, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(bottle).write(to: prefix.appendingPathComponent("bottle.json"), options: .atomic)
    }

    static func deleteBottle(_ bottle: Bottle, root: URL = BottleLibrary.defaultRoot) throws {
        let base = prefixesDir(root: root).resolvingSymlinksInPath().standardizedFileURL
        let target = base.appendingPathComponent(bottle.id.uuidString, isDirectory: true).standardizedFileURL
        guard target.deletingLastPathComponent() == base else {
            throw Problem("Bottle path is outside the Prefixes folder.")
        }
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
    }

    /// Switches a bottle to another installed engine of the same architecture, saving `previousEngineID` for rollback.
    static func switchEngine(
        bottle: inout Bottle,
        from current: InstalledBottleEngine?,
        to target: InstalledBottleEngine,
        root: URL = BottleLibrary.defaultRoot
    ) throws -> Bool {
        if let current, current.arch != target.arch {
            throw Problem("Cannot switch from \(current.arch) to \(target.arch). Create a new bottle for \(target.arch) engines.")
        }
        guard bottle.engineID != target.id else { return false }
        let refresh = EngineManifest.needsPrefixRefresh(from: current?.manifest, to: target.manifest)
        bottle.previousEngineID = bottle.engineID
        bottle.engineID = target.id
        if target.rendererDir(bottle.renderer.rawValue) == nil && bottle.renderer.availability(in: target) == .notShipped {
            bottle.renderer = target.availableRenderers.first ?? .wined3d
        }
        try writeBottleRecord(bottle, root: root)
        return refresh
    }

    /// Rolls a bottle back to its previous engine when still installed and matching architecture.
    static func rollbackEngine(
        bottle: inout Bottle,
        engines: [InstalledBottleEngine],
        root: URL = BottleLibrary.defaultRoot
    ) throws -> InstalledBottleEngine {
        guard let prevID = bottle.previousEngineID else { throw Problem("There is no earlier engine to roll back to.") }
        guard let previous = engines.first(where: { $0.id == prevID }) else {
            throw Problem("The earlier engine '\(prevID)' is no longer installed.")
        }
        let current = engines.first(where: { $0.id == bottle.engineID })
        _ = try switchEngine(bottle: &bottle, from: current, to: previous, root: root)
        return previous
    }

    static func launchSpec(
        bottle: Bottle,
        engine: InstalledBottleEngine,
        arguments: [String],
        rendererOverride: BottleRenderer? = nil,
        programEnv: [String: String] = [:],
        workingDirectory: URL? = nil,
        root: URL = BottleLibrary.defaultRoot
    ) throws -> BottleLaunchSpec {
        try BottleEngineStore.verifyIntegrity(of: engine)
        let prefix = prefixURL(for: bottle, root: root)
        let renderer = rendererOverride ?? bottle.renderer
        var env = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["WINEPREFIX"] = prefix.path
        env["WINEDEBUG"] = "-all"
        env["WINEARCH"] = "win64"
        env.merge(bottle.sync.environment) { _, new in new }
        if let baseEnv = engine.manifest.baseEnv { env.merge(baseEnv) { _, new in new } }
        let rendererEnv = try renderer.environment(engine: engine, bottlePrefix: prefix)
        env.merge(rendererEnv) { _, new in new }
        env.merge(bottle.env) { _, new in new }
        env.merge(programEnv) { _, new in new }
        return BottleLaunchSpec(
            executable: engine.wineBinary,
            arguments: arguments,
            environment: env,
            workingDirectory: workingDirectory ?? prefix
        )
    }

    static func makeProcess(_ spec: BottleLaunchSpec) -> Process {
        let task = Process()
        task.executableURL = spec.executable
        task.arguments = spec.arguments
        task.environment = spec.environment
        task.currentDirectoryURL = spec.workingDirectory
        task.standardInput = FileHandle.nullDevice
        return task
    }

    static func parseEnvLines(_ text: String) -> [String: String] {
        var result = [String: String]()
        for raw in text.split(separator: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: eq)...])
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    static func formatEnvLines(_ env: [String: String]) -> String {
        env.keys.sorted().map { "\($0)=\(env[$0] ?? "")" }.joined(separator: "\n")
    }
}
