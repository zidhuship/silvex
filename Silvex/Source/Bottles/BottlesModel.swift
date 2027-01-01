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
    @Published var allotStorageOpen = false
    @Published var storageSizes = [String: Int64]()
    @Published var diagnosticReport: BottleDiagnosticReport?
    @Published var logViewerText: String?
    @Published var editingProgramID: UUID?
    @Published var notice: String?
    @Published var problem: String?
    @Published var lastLog: String?

    let root: URL
    let builtInRoot: URL?
    let persistent: Bool
    let isPreview: Bool
    private var runningProcess: Process?
    private var userStopped = false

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

    // MARK: Storage & Virtual Drives

    func availableLetters(for bottle: Bottle) -> [String] {
        let used = BottleStorage.usedLetters(in: BottleRunner.prefixURL(for: bottle, root: root), existing: bottle.drives ?? [])
        return BottleStorage.allowedLetters.filter { !used.contains($0) }
    }

    func hostFreeBytes(at url: URL? = nil) -> Int64 {
        BottleStorage.hostFreeBytes(at: url ?? root)
    }

    func refreshStorageSizes(for bottle: Bottle) {
        let prefix = BottleRunner.prefixURL(for: bottle, root: root)
        let driveC = prefix.appendingPathComponent("drive_c", isDirectory: true)
        let drives = bottle.drives ?? []
        let bid = bottle.id
        let r = root
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var map = [String: Int64]()
            map["C"] = BottleStorage.directorySize(of: driveC)
            for d in drives {
                let target = BottleStorage.activeHostURL(for: d, bottleID: bid, root: r)
                map[d.normalizedLetter] = d.kind == .sparsebundle
                    ? BottleStorage.directorySize(of: URL(fileURLWithPath: d.path))
                    : BottleStorage.directorySize(of: target)
            }
            Task { @MainActor in self?.storageSizes = map }
        }
    }

    func allotDrive(letter: String, label: String, kind: BottleDriveKind, sizeGB: Int, customParent: URL?, for bottle: Bottle) {
        guard !locked else { return }
        busyText = "Creating drive \(letter.uppercased()):…"
        let r = root
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                let drive = try BottleStorage.provision(
                    bottle: bottle, letter: letter, label: label, kind: kind,
                    sizeGB: sizeGB, customParent: customParent, root: r
                )
                Task { @MainActor in
                    guard let self else { return }
                    self.busyText = ""
                    self.updateBottle(bottle.id) { b in
                        var list = b.drives ?? []
                        list.append(drive)
                        b.drives = list
                    }
                    self.allotStorageOpen = false
                    self.notice = "Allotted drive \(drive.windowsRoot) (\(drive.sizeGB) GB)."
                    if let updated = self.library.bottles.first(where: { $0.id == bottle.id }) {
                        self.refreshStorageSizes(for: updated)
                    }
                }
            } catch {
                Task { @MainActor in
                    self?.busyText = ""
                    self?.problem = error.localizedDescription
                }
            }
        }
    }

    func toggleMount(_ drive: BottleDrive, in bottle: Bottle) {
        guard !locked else { return }
        let prefix = BottleRunner.prefixURL(for: bottle, root: root)
        let mounted = BottleStorage.isMounted(drive: drive, bottleID: bottle.id, root: root)
        busyText = mounted ? "Unmounting \(drive.normalizedLetter):…" : "Mounting \(drive.normalizedLetter):…"
        let r = root
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                if mounted {
                    try BottleStorage.unmount(drive: drive, bottleID: bottle.id, root: r)
                } else {
                    try BottleStorage.mount(drive: drive, bottleID: bottle.id, in: prefix, root: r)
                }
                Task { @MainActor in
                    self?.busyText = ""
                    self?.refreshStorageSizes(for: bottle)
                }
            } catch {
                Task { @MainActor in
                    self?.busyText = ""
                    self?.problem = error.localizedDescription
                }
            }
        }
    }

    func revealDrive(_ drive: BottleDrive, in bottle: Bottle) {
        let target = BottleStorage.activeHostURL(for: drive, bottleID: bottle.id, root: root)
        let url = FileManager.default.fileExists(atPath: target.path) ? target : URL(fileURLWithPath: drive.path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func removeDrive(_ drive: BottleDrive, deleteFiles: Bool, from bottle: Bottle) {
        guard !locked else { return }
        let prefix = BottleRunner.prefixURL(for: bottle, root: root)
        busyText = "Removing \(drive.normalizedLetter):…"
        let r = root
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try BottleStorage.remove(drive: drive, bottleID: bottle.id, in: prefix, deleteFiles: deleteFiles, root: r)
                Task { @MainActor in
                    guard let self else { return }
                    self.busyText = ""
                    self.updateBottle(bottle.id) { b in
                        b.drives = (b.drives ?? []).filter { $0.id != drive.id }
                    }
                    self.notice = "Removed drive \(drive.windowsRoot)."
                    if let updated = self.library.bottles.first(where: { $0.id == bottle.id }) {
                        self.refreshStorageSizes(for: updated)
                    }
                }
            } catch {
                Task { @MainActor in
                    self?.busyText = ""
                    self?.problem = error.localizedDescription
                }
            }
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

    func runUtility(_ utility: BottleUtility, in bottle: Bottle) {
        guard !locked, let engine = engine(for: bottle) else { return }
        launch(bottle: bottle, engine: engine, arguments: utility.arguments, rendererOverride: .wined3d, label: "Opening \(utility.name)…")
    }

    func quickRunExecutable(in bottle: Bottle) {
        guard !locked, let engine = engine(for: bottle) else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "exe") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        launch(
            bottle: bottle,
            engine: engine,
            arguments: [url.path],
            workingDirectory: url.deletingLastPathComponent(),
            label: "Running \(url.lastPathComponent)…"
        )
    }

    func killWineserver(for bottle: Bottle) {
        guard let engine = engine(for: bottle),
              FileManager.default.isExecutableFile(atPath: engine.wineserverBinary.path) else {
            problem = "Engine wineserver binary not found."
            return
        }
        userStopped = true
        runningProcess?.terminate()
        let kill = Process()
        kill.executableURL = engine.wineserverBinary
        kill.arguments = ["-k"]
        var env = ProcessInfo.processInfo.environment
        env["WINEPREFIX"] = BottleRunner.prefixURL(for: bottle, root: root).path
        kill.environment = env
        do {
            try kill.run()
            kill.waitUntilExit()
            runningProcess = nil
            runningBottleID = nil
            busyText = ""
            notice = "Stopped all Wine processes for \(bottle.name)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func applyPreset(_ preset: BottlePreset, to bottle: Bottle) {
        let available = engine(for: bottle)?.availableRenderers ?? [.wined3d]
        updateBottle(bottle.id) { $0.applyPreset(preset, availableRenderers: available) }
        notice = "Applied preset: \(preset.name)."
    }

    func runDiagnostics(for bottle: Bottle) {
        let eng = engine(for: bottle)
        let r = root
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let report = BottleDiagnostics.run(bottle: bottle, engine: eng, root: r)
            Task { @MainActor in self?.diagnosticReport = report }
        }
    }

    func openLastLog(for bottle: Bottle) {
        let logURL = BottleRunner.prefixURL(for: bottle, root: root).appendingPathComponent("logs/last-run.log")
        if let text = try? String(contentsOf: logURL, encoding: .utf8), !text.isEmpty {
            logViewerText = text
        } else if let lastLog, !lastLog.isEmpty {
            logViewerText = lastLog
        } else {
            notice = "No run log recorded yet for \(bottle.name)."
        }
    }

    func exportShortcut(for program: BottleProgram, in bottle: Bottle) {
        guard let engine = engine(for: bottle) else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export .app Here"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            let appURL = try BottleGameApp.exportShortcutApp(
                program: program,
                bottle: bottle,
                engine: engine,
                destinationDir: dest,
                inputSettings: inputProvider(),
                root: root
            )
            NSWorkspace.shared.activateFileViewerSelecting([appURL])
            notice = "Exported \(appURL.lastPathComponent)."
        } catch {
            problem = error.localizedDescription
        }
    }

    func updateProgramArguments(_ rawArgs: String, programID: UUID, bottleID: UUID) {
        let parsed = Self.splitArguments(rawArgs)
        updateBottle(bottleID) { b in
            if let i = b.programs.firstIndex(where: { $0.id == programID }) {
                b.programs[i].arguments = parsed
            }
        }
    }

    nonisolated static func splitArguments(_ raw: String) -> [String] {
        var args = [String]()
        var cur = ""
        var quote: Character?
        var escaping = false
        for ch in raw {
            if escaping { cur.append(ch); escaping = false; continue }
            if ch == "\\" && quote != "'" { escaping = true; continue }
            if let q = quote {
                if ch == q { quote = nil } else { cur.append(ch) }
                continue
            }
            if ch == "\"" || ch == "'" { quote = ch; continue }
            if ch.isWhitespace {
                if !cur.isEmpty { args.append(cur); cur = "" }
                continue
            }
            cur.append(ch)
        }
        if !cur.isEmpty { args.append(cur) }
        return args
    }

    func stopRunning() {
        userStopped = true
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

    var inputProvider: () -> InputSettings = { InputSettings() }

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
                inputSettings: inputProvider(),
                root: root
            )
        } catch {
            problem = error.localizedDescription
            return
        }
        runningBottleID = bottle.id
        userStopped = false
        busyText = label
        let logDir = BottleRunner.prefixURL(for: bottle, root: root).appendingPathComponent("logs", isDirectory: true)
        let logFile = logDir.appendingPathComponent("last-run.log")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let process = BottleRunner.makeProcess(spec)
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            var ring = [String]()
            var leftover = ""
            let ringCap = 250
            let lock = NSLock()
            pipe.fileHandleForReading.readabilityHandler = { fh in
                let chunk = fh.availableData
                guard !chunk.isEmpty, let str = String(data: chunk, encoding: .utf8) else { return }
                lock.lock()
                leftover += str
                let parts = leftover.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                leftover = parts.last ?? ""
                for line in parts.dropLast() {
                    ring.append(line)
                    if ring.count > ringCap { ring.removeFirst(ring.count - ringCap) }
                }
                lock.unlock()
            }
            do {
                try process.run()
                Task { @MainActor in self?.runningProcess = process }
                process.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil
                let tailData = pipe.fileHandleForReading.readDataToEndOfFile()
                lock.lock()
                if let tailStr = String(data: tailData, encoding: .utf8), !tailStr.isEmpty {
                    leftover += tailStr
                }
                if !leftover.isEmpty {
                    ring.append(leftover)
                    if ring.count > ringCap { ring.removeFirst(ring.count - ringCap) }
                }
                let log = ring.joined(separator: "\n")
                lock.unlock()
                let code = process.terminationStatus
                let header = "=== \(bottle.name) · exit \(code) · \(Date()) ===\n"
                try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
                try? (header + log + "\n").write(to: logFile, atomically: true, encoding: .utf8)
                Task { @MainActor in
                    guard let self else { return }
                    let stoppedByUser = self.userStopped
                    self.userStopped = false
                    self.runningProcess = nil
                    self.runningBottleID = nil
                    self.busyText = ""
                    if !log.isEmpty { self.lastLog = log }
                    if code != 0 && !stoppedByUser {
                        self.problem = "Wine stopped with code \(code)."
                    }
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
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
