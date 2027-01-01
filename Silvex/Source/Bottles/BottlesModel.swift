// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

/// State controller for the General Windows Bottles & multi-engine manifest mode.
/// Persists strictly under `~/Library/Application Support/Silvex/Bottles/` so it never
/// alters Silvex's primary `Library.json` or built-in engine.
@MainActor final class BottlesModel: ObservableObject {
    @Published var library = BottleLibrary()
    @Published var engines = [InstalledBottleEngine]()
    @Published var runningBottleID: UUID?
    @Published var busyText = ""
    @Published var installProgress: Double = 0
    @Published var pendingManifest: EngineManifest?
    @Published var acceptedDraft = Set<String>()
    @Published var includeOptional = true
    @Published var manifestURLOpen = false
    @Published var manifestURLText = ""
    @Published var createBottleOpen = false
    @Published var notice: String?
    @Published var problem: String?
    @Published var lastLog: String?

    let root: URL
    let builtInRoot: URL?
    let persistent: Bool
    let isPreview: Bool
    private var runningProcess: Process?

    var locked: Bool { !busyText.isEmpty || runningBottleID != nil }
    var selectedBottle: Bottle? { library.selected }

    init(root: URL = BottleLibrary.defaultRoot, builtInRoot: URL? = Installer.root, persistent: Bool = true, preview: Bool = false) {
        self.root = root
        self.builtInRoot = builtInRoot
        self.isPreview = preview
        self.persistent = persistent && !preview
        if preview {
            let demoManifest = EngineManifest(
                id: "wine-11-r1",
                displayName: "Wine 11 (CrossOver 26.3)",
                arch: "x86_64",
                minMacOS: "15.0",
                requires: ["rosetta2"],
                defaultRenderer: "dxmt",
                acceptedLicenses: [BottleEngineStore.d3dMetalLicenseID],
                components: [
                    "wine": .init(kind: "engine", url: URL(fileURLWithPath: "/dev/null"), sha256: String(repeating: "a", count: 64), extract: .init(into: "engine"), version: "11.0"),
                    "dxmt": .init(kind: "renderer", url: URL(fileURLWithPath: "/dev/null"), sha256: String(repeating: "b", count: 64), extract: .init(into: "renderers/dxmt/wine")),
                    "d3dmetal": .init(kind: "renderer", url: URL(fileURLWithPath: "/dev/null"), sha256: String(repeating: "c", count: 64), optional: true, acceptance: BottleEngineStore.d3dMetalLicenseID, extract: .init(into: "renderers/d3dmetal/wine"))
                ]
            )
            let demoEngine = InstalledBottleEngine(manifest: demoManifest, root: URL(fileURLWithPath: "/dev/null"), isBuiltInSilvex: false)
            engines = [demoEngine]
            let demoBottle = Bottle(
                name: "Windows Apps",
                engineID: demoEngine.id,
                renderer: .dxmt,
                sync: .msync,
                programs: [BottleProgram(name: "Launcher", path: "/Applications/Example.exe")]
            )
            library = BottleLibrary(bottles: [demoBottle], selectedID: demoBottle.id)
            return
        }
        refresh()
    }

    func refresh() {
        guard !isPreview else { return }
        engines = BottleEngineStore.listInstalled(root: root, builtInRoot: builtInRoot)
        if persistent {
            do { library = try BottleLibrary.load(from: root) }
            catch { problem = "Could not read Bottles library: \(error.localizedDescription)" }
        }
    }

    func save() {
        guard persistent else { return }
        do { try library.save(to: root) }
        catch { problem = "Could not save Bottles library: \(error.localizedDescription)" }
    }

    func engine(for bottle: Bottle) -> InstalledBottleEngine? {
        engines.first { $0.id == bottle.engineID }
    }

    func compatibleEngines(for bottle: Bottle) -> [InstalledBottleEngine] {
        guard let current = engine(for: bottle) else { return engines }
        return engines.filter { $0.arch == current.arch }
    }

    func selectBottle(_ id: UUID) {
        library.selectedID = id
        save()
    }

    // MARK: Engine manifests

    func pickManifestFile() {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadManifest(from: url)
    }

    func loadManifestFromText() {
        let trimmed = manifestURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "") else {
            problem = "Enter a valid HTTPS, HTTP, or file URL for an engine manifest."
            return
        }
        manifestURLOpen = false
        loadManifest(from: url)
    }

    func loadManifest(from url: URL) {
        busyText = "Checking manifest…"
        installProgress = 0
        Task {
            do {
                let manifest = try await BottleEngineStore.loadManifest(from: url)
                pendingManifest = manifest
                acceptedDraft = []
                includeOptional = true
                busyText = ""
            } catch {
                busyText = ""
                problem = error.localizedDescription
            }
        }
    }

    func installPendingManifest() {
        guard let manifest = pendingManifest else { return }
        let accepted = acceptedDraft
        let optional = includeOptional
        pendingManifest = nil
        busyText = "Installing \(manifest.displayName)…"
        installProgress = 0
        Task {
            do {
                let installed = try await BottleEngineStore.install(
                    manifest: manifest,
                    acceptedLicenses: accepted,
                    includeOptional: optional,
                    root: root
                ) { [weak self] step, value in
                    Task { @MainActor in
                        self?.busyText = step
                        self?.installProgress = value
                    }
                }
                busyText = ""
                installProgress = 0
                refresh()
                notice = "Installed \(installed.displayName)."
            } catch {
                busyText = ""
                installProgress = 0
                problem = error.localizedDescription
            }
        }
    }

    func verifyEngine(_ engine: InstalledBottleEngine) {
        do {
            try BottleEngineStore.verifyIntegrity(of: engine)
            notice = "\(engine.displayName) passed its integrity check."
        } catch {
            problem = error.localizedDescription
        }
    }

    func acceptLicense(_ license: String, for engine: InstalledBottleEngine) {
        guard !engine.isBuiltInSilvex else { return }
        do {
            _ = try BottleEngineStore.acceptLicense(license, for: engine.id, root: root)
            refresh()
            notice = "Recorded license acceptance for \(engine.displayName)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func uninstallEngine(_ engine: InstalledBottleEngine) {
        guard !locked else { return }
        do {
            try BottleEngineStore.uninstall(engineID: engine.id, referencedBy: library.bottles, root: root)
            refresh()
            notice = "Removed \(engine.displayName)."
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Bottles

    func createBottle(name: String, engineID: String, renderer: BottleRenderer, sync: BottleSync) {
        guard let engine = engines.first(where: { $0.id == engineID }) else {
            problem = "Choose an installed engine first."
            return
        }
        do {
            let bottle = try BottleRunner.createBottle(name: name, engine: engine, renderer: renderer, sync: sync, root: root)
            library.bottles.append(bottle)
            library.selectedID = bottle.id
            save()
            createBottleOpen = false
            notice = "Created bottle \(bottle.name)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func deleteBottle(_ bottle: Bottle) {
        guard !locked else { return }
        do {
            try BottleRunner.deleteBottle(bottle, root: root)
            library.bottles.removeAll { $0.id == bottle.id }
            if library.selectedID == bottle.id { library.selectedID = library.bottles.first?.id }
            save()
            notice = "Removed bottle \(bottle.name)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func updateBottle(_ id: UUID, _ change: (inout Bottle) -> Void) {
        guard let index = library.bottles.firstIndex(where: { $0.id == id }) else { return }
        var updated = library.bottles[index]
        change(&updated)
        library.bottles[index] = updated
        if persistent { try? BottleRunner.writeBottleRecord(updated, root: root) }
        save()
    }

    func switchEngine(for bottleID: UUID, to target: InstalledBottleEngine) {
        guard !locked, let index = library.bottles.firstIndex(where: { $0.id == bottleID }) else { return }
        var updated = library.bottles[index]
        let current = engine(for: updated)
        do {
            let needsRefresh = try BottleRunner.switchEngine(bottle: &updated, from: current, to: target, root: root)
            library.bottles[index] = updated
            save()
            if needsRefresh {
                notice = "Switched to \(target.displayName). Refresh the prefix before launching if needed."
            } else {
                notice = "Switched to \(target.displayName)."
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    func rollbackEngine(for bottleID: UUID) {
        guard !locked, let index = library.bottles.firstIndex(where: { $0.id == bottleID }) else { return }
        var updated = library.bottles[index]
        do {
            let restored = try BottleRunner.rollbackEngine(bottle: &updated, engines: engines, root: root)
            library.bottles[index] = updated
            save()
            notice = "Rolled back to \(restored.displayName)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func openPrefixInFinder(_ bottle: Bottle) {
        let dir = BottleRunner.prefixURL(for: bottle, root: root)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(dir)
    }

    // MARK: Programs & Wine execution

    func pickProgram(for bottleID: UUID) {
        guard !locked else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        addProgram(url, to: bottleID)
    }

    func addProgram(_ url: URL, to bottleID: UUID) {
        let name = url.deletingPathExtension().lastPathComponent
        let program = BottleProgram(name: name.isEmpty ? url.lastPathComponent : name, path: url.path)
        updateBottle(bottleID) { $0.programs.append(program) }
    }

    func removeProgram(_ programID: UUID, from bottleID: UUID) {
        updateBottle(bottleID) { $0.programs.removeAll { $0.id == programID } }
    }

    func refreshPrefix(_ bottle: Bottle) {
        guard !locked, let engine = engine(for: bottle) else { return }
        launch(bottle: bottle, engine: engine, arguments: ["wineboot", "-u"], rendererOverride: .wined3d, label: "Refreshing prefix…")
    }

    func run(_ program: BottleProgram, in bottle: Bottle) {
        guard !locked, let engine = engine(for: bottle) else { return }
        let programURL = URL(fileURLWithPath: program.path)
        let args = [program.path] + program.arguments
        updateBottle(bottle.id) { b in
            b.lastUsed = Date()
            if let i = b.programs.firstIndex(where: { $0.id == program.id }) {
                b.programs[i].lastPlayed = Date()
            }
        }
        launch(
            bottle: bottle,
            engine: engine,
            arguments: args,
            rendererOverride: program.renderer,
            programEnv: program.env,
            workingDirectory: programURL.deletingLastPathComponent(),
            label: "Running \(program.name)…"
        )
    }

    func stopRunning() {
        runningProcess?.terminate()
        if let bottle = library.bottles.first(where: { $0.id == runningBottleID }),
           let engine = engine(for: bottle),
           FileManager.default.isExecutableFile(atPath: engine.wineserverBinary.path) {
            let kill = Process()
            kill.executableURL = engine.wineserverBinary
            kill.arguments = ["-k"]
            var env = ProcessInfo.processInfo.environment
            env["WINEPREFIX"] = BottleRunner.prefixURL(for: bottle, root: root).path
            kill.environment = env
            try? kill.run()
        }
    }

    private func launch(
        bottle: Bottle,
        engine: InstalledBottleEngine,
        arguments: [String],
        rendererOverride: BottleRenderer? = nil,
        programEnv: [String: String] = [:],
        workingDirectory: URL? = nil,
        label: String
    ) {
        let spec: BottleLaunchSpec
        do {
            spec = try BottleRunner.launchSpec(
                bottle: bottle,
                engine: engine,
                arguments: arguments,
                rendererOverride: rendererOverride,
                programEnv: programEnv,
                workingDirectory: workingDirectory,
                root: root
            )
        } catch {
            problem = error.localizedDescription
            return
        }
        runningBottleID = bottle.id
        busyText = label
        let root = self.root
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = BottleRunner.makeProcess(spec)
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            var lines = [String]()
            do {
                try process.run()
                Task { @MainActor in self?.runningProcess = process }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let text = String(data: data, encoding: .utf8) ?? ""
                lines = text.split(separator: "\n").suffix(40).map(String.init)
                let code = process.terminationStatus
                let log = lines.joined(separator: "\n")
                _ = root
                Task { @MainActor in
                    self?.runningProcess = nil
                    self?.runningBottleID = nil
                    self?.busyText = ""
                    if !log.isEmpty { self?.lastLog = log }
                    if code != 0 {
                        self?.problem = "Wine stopped with code \(code)."
                    }
                }
            } catch {
                Task { @MainActor in
                    self?.runningProcess = nil
                    self?.runningBottleID = nil
                    self?.busyText = ""
                    self?.problem = error.localizedDescription
                }
            }
        }
    }
}
