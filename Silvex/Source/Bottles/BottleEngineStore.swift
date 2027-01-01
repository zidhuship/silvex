// SPDX-License-Identifier: GPL-3.0-or-later
// Checksum-verified manifest engine store, integrity checker, and safe archive extractor for Silvex Bottles.
import CryptoKit
import Foundation

enum BottleEngineStore {
    static let builtInID = "silvex-builtin"
    static let d3dMetalLicenseID = "apple-gptk-license-2023-08-17"

    static func enginesDir(root: URL = BottleLibrary.defaultRoot) -> URL {
        root.appendingPathComponent("Engines", isDirectory: true)
    }

    /// Loads and validates a manifest JSON file from disk or an HTTPS/HTTP URL.
    static func loadManifest(from url: URL) async throws -> EngineManifest {
        let data: Data
        if url.isFileURL {
            data = try Data(contentsOf: url)
        } else {
            guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), !(url.host ?? "").isEmpty else {
                throw Problem("Use an HTTP/HTTPS URL or a local manifest JSON file.")
            }
            let (fetched, response) = try await URLSession.shared.data(from: url)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw Problem("Could not download manifest (HTTP \(http.statusCode)).")
            }
            data = fetched
        }
        let manifest = try JSONDecoder().decode(EngineManifest.self, from: data)
        try manifest.validate()
        return manifest
    }

    /// Computes SHA-256 hex digest of a file via streaming reads.
    static func sha256(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Discovers Silvex's built-in engine (read-only) plus all manifest-installed engines.
    static func listInstalled(root: URL = BottleLibrary.defaultRoot, builtInRoot: URL? = Installer.root) -> [InstalledBottleEngine] {
        var result = [InstalledBottleEngine]()
        if let builtInRoot, let builtIn = builtInEngine(at: builtInRoot) {
            result.append(builtIn)
        }
        let fm = FileManager.default
        let dir = enginesDir(root: root)
        guard let items = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else {
            return result
        }
        for item in items.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            if item.lastPathComponent.hasPrefix(".staging-") { continue }
            let manifestURL = item.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(EngineManifest.self, from: data) else { continue }
            result.append(InstalledBottleEngine(manifest: manifest, root: item, isBuiltInSilvex: false))
        }
        return result
    }

    /// Exposes the installed Silvex Engine as a read-only entry in the multi-engine list.
    static func builtInEngine(at engineRoot: URL) -> InstalledBottleEngine? {
        let fm = FileManager.default
        let wineDir = engineRoot.appendingPathComponent("target/wine-cx/bin")
        let hasWine = fm.isExecutableFile(atPath: wineDir.appendingPathComponent("wine64").path)
            || fm.isExecutableFile(atPath: wineDir.appendingPathComponent("wine").path)
        guard hasWine else { return nil }
        let version = (try? String(contentsOf: engineRoot.appendingPathComponent(".silvex-prebuilt"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "custom"
        let hasWoW64 = fm.fileExists(atPath: engineRoot.appendingPathComponent("target/wine-cx/lib/wine/i386-windows/ntdll.dll").path)
            && fm.fileExists(atPath: engineRoot.appendingPathComponent("target/wine-cx/lib/wine/x86_64-windows/wow64.dll").path)
        let hasD3D = fm.fileExists(atPath: engineRoot.appendingPathComponent("target/wine-cx/lib/external/D3DMetal.framework").path)
        var components: [String: EngineManifest.Component] = [
            "wine": .init(
                kind: "engine",
                url: URL(fileURLWithPath: engineRoot.path),
                sha256: String(repeating: "0", count: 64),
                extract: .init(into: "engine"),
                version: hasWoW64 ? "wow64-26.3.0" : version
            )
        ]
        if hasD3D {
            components["d3dmetal"] = .init(
                kind: "renderer",
                url: URL(fileURLWithPath: engineRoot.appendingPathComponent("target/wine-cx/lib/external").path),
                sha256: String(repeating: "0", count: 64),
                extract: .init(into: "renderers/d3dmetal/external")
            )
        }
        let label = hasWoW64 ? "Silvex WoW64 Engine (CrossOver 26.3.0 · i386+x86_64)" : "Silvex Engine (\(version))"
        let notes = hasWoW64
            ? ["32-bit and 64-bit Windows support (WoW64), SDL2 controllers, async rumble, OpenCL, and Game Mode."]
            : ["Managed by Silvex Setup. Used by the Play page and available for Bottles."]
        let manifest = EngineManifest(
            id: builtInID,
            displayName: label,
            arch: "x86_64",
            minMacOS: "15.0",
            requires: ["rosetta2"],
            notes: notes,
            defaultRenderer: hasD3D ? "d3dmetal" : "wined3d",
            acceptedLicenses: hasD3D ? [d3dMetalLicenseID] : nil,
            components: components
        )
        return InstalledBottleEngine(manifest: manifest, root: engineRoot, isBuiltInSilvex: true)
    }

    /// Checks essential Wine binaries and ensures critical folders aren't symlinks escaping the engine root.
    static func verifyIntegrity(of engine: InstalledBottleEngine) throws {
        let fm = FileManager.default
        if engine.isBuiltInSilvex {
            guard fm.isExecutableFile(atPath: engine.wineBinary.path),
                  fm.isExecutableFile(atPath: engine.wineserverBinary.path) else {
                throw Problem("Silvex's built-in engine is missing Wine binaries. Repair it in Setup.")
            }
            return
        }
        let base = engine.root.resolvingSymlinksInPath().standardizedFileURL
        guard fm.fileExists(atPath: base.appendingPathComponent("manifest.json").path) else {
            throw Problem("Engine \(engine.id) is missing manifest.json.")
        }
        let wine = engine.wineBinary
        let server = engine.wineserverBinary
        guard fm.isExecutableFile(atPath: wine.path) else {
            throw Problem("Engine \(engine.id) is missing an executable Wine binary.")
        }
        guard fm.isExecutableFile(atPath: server.path) else {
            throw Problem("Engine \(engine.id) is missing an executable wineserver binary.")
        }
        let unixDir = base.appendingPathComponent("engine/lib/wine/\(engine.manifest.unixLibDir)")
        for required in [wine, server, unixDir] {
            let resolved = required.resolvingSymlinksInPath().standardizedFileURL.path
            guard resolved == base.path || resolved.hasPrefix(base.path + "/") else {
                throw Problem("Engine \(engine.id) contains a link pointing outside its folder.")
            }
        }
        guard fm.fileExists(atPath: unixDir.appendingPathComponent("ntdll.so").path) else {
            throw Problem("Engine \(engine.id) is missing ntdll.so in \(engine.manifest.unixLibDir).")
        }
    }

    /// Downloads/copies, verifies SHA-256, extracts safely in deterministic order, verifies integrity,
    /// and atomically commits `Engines/<id>/`. A manifest's own `acceptedLicenses` never grants consent.
    static func install(
        manifest: EngineManifest,
        acceptedLicenses: Set<String> = [],
        includeOptional: Bool = true,
        root: URL = BottleLibrary.defaultRoot,
        progress: @escaping @Sendable (String, Double) -> Void = { _, _ in }
    ) async throws -> InstalledBottleEngine {
        try manifest.validate()
        let currentOS = EngineManifest.currentMacOS
        guard manifest.runs(onMacOS: currentOS) else {
            throw Problem("Engine \(manifest.displayName) requires macOS \(manifest.minMacOS) or later (this Mac has \(currentOS)).")
        }
        let fm = FileManager.default
        let dir = enginesDir(root: root)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let target = dir.appendingPathComponent(manifest.id, isDirectory: true)
        let staging = dir.appendingPathComponent(".staging-\(manifest.id)-\(UUID().uuidString)", isDirectory: true)
        let downloads = staging.appendingPathComponent(".downloads", isDirectory: true)
        let engineStage = staging.appendingPathComponent("tree", isDirectory: true)
        try fm.createDirectory(at: downloads, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: engineStage, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: staging) }

        // Preserve licenses already accepted locally on an existing install of the same ID.
        let priorAccepted: Set<String> = {
            let oldURL = target.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: oldURL),
                  let old = try? JSONDecoder().decode(EngineManifest.self, from: data) else { return [] }
            return Set(old.acceptedLicenses ?? [])
        }()
        let consent = priorAccepted.union(acceptedLicenses)

        let selected = manifest.orderedComponents.filter { _, component in
            guard component.isOptional else { return true }
            if let acceptance = component.acceptance, !acceptance.isEmpty {
                return consent.contains(acceptance)
            }
            return includeOptional
        }

        var populatedDirs = Set<String>()
        for (index, item) in selected.enumerated() {
            let (name, component) = item
            let fraction = Double(index) / Double(max(1, selected.count))
            progress("Fetching \(name)…", fraction)
            let localFile = downloads.appendingPathComponent(name)
            try await fetch(component.url, to: localFile)
            progress("Verifying \(name)…", fraction + 0.3 / Double(max(1, selected.count)))
            let digest = try sha256(of: localFile)
            guard digest.lowercased() == component.sha256.lowercased() else {
                throw Problem("Checksum mismatch for component '\(name)'. Expected \(component.sha256.prefix(12))…, got \(digest.prefix(12))….")
            }
            progress("Installing \(name)…", fraction + 0.6 / Double(max(1, selected.count)))
            if let extract = component.extract {
                let dest = engineStage.appendingPathComponent(extract.into)
                let isDirDest = !extract.into.contains(".") || !isPlainFileArchive(component.url)
                if isDirDest && populatedDirs.contains(extract.into) {
                    throw Problem("Component '\(name)' refuses to overwrite already populated directory '\(extract.into)'.")
                }
                try extractArchive(localFile, sourceURL: component.url, extract: extract, into: dest, engineRoot: engineStage)
                if isDirDest { populatedDirs.insert(extract.into) }
            } else {
                let tools = engineStage.appendingPathComponent("tools", isDirectory: true)
                try fm.createDirectory(at: tools, withIntermediateDirectories: true)
                let dest = tools.appendingPathComponent(name)
                try? fm.removeItem(at: dest)
                try fm.copyItem(at: localFile, to: dest)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            }
            try? fm.removeItem(at: localFile)
        }

        var installedManifest = manifest
        installedManifest.acceptedLicenses = consent.isEmpty ? nil : consent.sorted()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(installedManifest).write(to: engineStage.appendingPathComponent("manifest.json"), options: .atomic)

        let candidate = InstalledBottleEngine(manifest: installedManifest, root: engineStage, isBuiltInSilvex: false)
        try verifyIntegrity(of: candidate)

        // Atomic swap with rollback if moving the new tree into place fails.
        let backup = dir.appendingPathComponent(".backup-\(manifest.id)-\(UUID().uuidString)", isDirectory: true)
        var movedOld = false
        if fm.fileExists(atPath: target.path) {
            try fm.moveItem(at: target, to: backup)
            movedOld = true
        }
        do {
            try fm.moveItem(at: engineStage, to: target)
            if movedOld { try? fm.removeItem(at: backup) }
        } catch {
            if movedOld { try? fm.moveItem(at: backup, to: target) }
            throw error
        }
        progress("Ready", 1.0)
        return InstalledBottleEngine(manifest: installedManifest, root: target, isBuiltInSilvex: false)
    }

    static func acceptLicense(_ license: String, for engineID: String, root: URL = BottleLibrary.defaultRoot) throws -> InstalledBottleEngine {
        guard !license.isEmpty else { throw Problem("License identifier cannot be empty.") }
        let target = enginesDir(root: root).appendingPathComponent(engineID, isDirectory: true)
        let manifestURL = target.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw Problem("Engine '\(engineID)' is not installed.")
        }
        var manifest = try JSONDecoder().decode(EngineManifest.self, from: Data(contentsOf: manifestURL))
        var accepted = Set(manifest.acceptedLicenses ?? [])
        accepted.insert(license)
        manifest.acceptedLicenses = accepted.sorted()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(manifest).write(to: manifestURL, options: .atomic)
        return InstalledBottleEngine(manifest: manifest, root: target, isBuiltInSilvex: false)
    }

    static func uninstall(engineID: String, referencedBy bottles: [Bottle], root: URL = BottleLibrary.defaultRoot) throws {
        guard engineID != builtInID else {
            throw Problem("Silvex's built-in engine is managed from Setup.")
        }
        guard !bottles.contains(where: { $0.engineID == engineID }) else {
            throw Problem("Switch or remove bottles using engine '\(engineID)' before removing it.")
        }
        guard EngineManifest.isManifestName(engineID) else { throw Problem("Invalid engine ID.") }
        let dir = enginesDir(root: root).resolvingSymlinksInPath().standardizedFileURL
        let target = dir.appendingPathComponent(engineID, isDirectory: true).standardizedFileURL
        guard target.deletingLastPathComponent() == dir else { throw Problem("Engine path is outside the Engines folder.") }
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
    }

    private static func fetch(_ url: URL, to destination: URL) async throws {
        let fm = FileManager.default
        if url.isFileURL {
            guard fm.fileExists(atPath: url.path) else { throw Problem("Missing local component file: \(url.lastPathComponent)") }
            try fm.copyItem(at: url, to: destination)
            return
        }
        let (tempURL, response) = try await URLSession.shared.download(from: url)
        defer { try? fm.removeItem(at: tempURL) }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw Problem("Download failed for \(url.lastPathComponent) (HTTP \(http.statusCode)).")
        }
        try fm.moveItem(at: tempURL, to: destination)
    }

    private static func isPlainFileArchive(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return ![".tar.gz", ".tgz", ".tar.xz", ".txz", ".tar.bz2", ".tar", ".zip"].contains(where: name.hasSuffix)
    }

    private static func extractArchive(_ file: URL, sourceURL: URL, extract: EngineManifest.Extract, into dest: URL, engineRoot: URL) throws {
        let fm = FileManager.default
        let resolvedRoot = engineRoot.resolvingSymlinksInPath().standardizedFileURL.path
        let destParent = dest.deletingLastPathComponent()
        try fm.createDirectory(at: destParent, withIntermediateDirectories: true)
        guard dest.standardizedFileURL.path.hasPrefix(resolvedRoot + "/") else {
            throw Problem("Extraction destination escapes the engine folder.")
        }
        let name = sourceURL.lastPathComponent.lowercased()
        if isPlainFileArchive(sourceURL) {
            try? fm.removeItem(at: dest)
            try fm.copyItem(at: file, to: dest)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            return
        }
        let unpack = engineRoot.deletingLastPathComponent().appendingPathComponent(".unpack-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: unpack, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: unpack) }

        let entries: [String]
        if name.hasSuffix(".zip") {
            entries = try runTool("/usr/bin/unzip", ["-Z1", file.path]).split(separator: "\n").map(String.init)
            try validateArchiveEntries(entries)
            _ = try runTool("/usr/bin/unzip", ["-q", file.path, "-d", unpack.path])
        } else {
            entries = try runTool("/usr/bin/tar", ["-tf", file.path]).split(separator: "\n").map(String.init)
            try validateArchiveEntries(entries)
            _ = try runTool("/usr/bin/tar", ["-xf", file.path, "-C", unpack.path, "--no-same-owner"])
        }
        try validateNoEscapingSymlinks(inside: unpack)

        let selectedSubpath = extract.subpath ?? extract.strip
        let sourceDir: URL
        if let selectedSubpath {
            let candidate = unpack.appendingPathComponent(selectedSubpath)
            guard fm.fileExists(atPath: candidate.path) else {
                throw Problem("Archive did not contain expected path '\(selectedSubpath)'.")
            }
            sourceDir = candidate
        } else {
            sourceDir = unpack
        }
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        let children = try fm.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: nil)
        for child in children {
            let target = dest.appendingPathComponent(child.lastPathComponent)
            try? fm.removeItem(at: target)
            try fm.moveItem(at: child, to: target)
        }
    }

    private static func validateArchiveEntries(_ entries: [String]) throws {
        for raw in entries {
            let path = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if path.isEmpty || path == "./" || path == "." { continue }
            guard !path.hasPrefix("/"), !path.contains("\\"), !path.utf8.contains(0),
                  !path.split(separator: "/").contains("..") else {
                throw Problem("Archive contains an unsafe path: \(path)")
            }
        }
    }

    private static func validateNoEscapingSymlinks(inside root: URL) throws {
        let fm = FileManager.default
        let base = root.resolvingSymlinksInPath().standardizedFileURL.path
        guard let walk = fm.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return }
        for case let item as URL in walk {
            let values = try item.resourceValues(forKeys: [.isSymbolicLinkKey])
            guard values.isSymbolicLink == true else { continue }
            let target = try fm.destinationOfSymbolicLink(atPath: item.path)
            guard !target.hasPrefix("/") else {
                throw Problem("Archive contains an absolute symbolic link: \(item.lastPathComponent)")
            }
            let resolved = item.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL.path
            guard resolved == base || resolved.hasPrefix(base + "/") else {
                throw Problem("Archive contains a symbolic link pointing outside the engine folder.")
            }
        }
    }

    @discardableResult
    private static func runTool(_ executable: String, _ arguments: [String]) throws -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: executable)
        task.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        task.standardOutput = out
        task.standardError = err
        try task.run()
        let stdout = out.fileHandleForReading.readDataToEndOfFile()
        let stderr = err.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let msg = String(data: stderr, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw Problem(msg.isEmpty ? "Command \(URL(fileURLWithPath: executable).lastPathComponent) failed." : msg)
        }
        return String(data: stdout, encoding: .utf8) ?? ""
    }
}
