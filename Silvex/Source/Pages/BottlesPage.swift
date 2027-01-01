// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct BottlesPage: View {
    @ObservedObject var store: Store
    @ObservedObject var model: BottlesModel
    @LocalState private var envDraft = ""
    @LocalState private var dllDraft = ""
    @LocalState private var editingEnvFor: UUID?

    private var activeBottle: Bottle? { model.selectedBottle }

    var body: some View {
        PageView(title: "Bottles", detail: "Run general Windows games with checksum-verified engines, switching and rollback.") {
            Button(tr("Install Manifest…")) { model.pickManifestFile() }.glassButton().disabled(model.locked)
            Button(tr("Manifest URL…")) { model.manifestURLText = ""; model.manifestURLOpen = true }.glassButton().disabled(model.locked)
            Button(tr("New Bottle")) { model.createBottleOpen = true }.glassButton(blue: true).disabled(model.locked || model.engines.isEmpty)
        } content: {
            if !model.busyText.isEmpty {
                Row(title: model.busyText, detail: model.runningBottleID != nil ? "Running in isolated Wine prefix" : "Verifying checksums before installing") {
                    if model.runningBottleID != nil {
                        Button(tr("Stop")) { model.stopRunning() }.glassButton()
                    } else {
                        ProgressView(value: model.installProgress).frame(width: 120)
                    }
                }
            }

            Heading("Engines", "cpu.fill")
            if model.engines.isEmpty {
                Row(title: "No engines installed", detail: "Install a Silvex engine manifest JSON file or finish Setup.") {
                    Button(tr("Install Manifest…")) { model.pickManifestFile() }.glassButton()
                }
            } else {
                ForEach(model.engines) { engine in
                    engineRow(engine)
                }
            }

            Heading("Bottles", "shippingbox.fill")
            if model.library.bottles.isEmpty {
                Row(title: "No bottles yet", detail: "Create an isolated Windows prefix pinned to any installed engine.") {
                    Button(tr("New Bottle")) { model.createBottleOpen = true }.glassButton(blue: true).disabled(model.engines.isEmpty)
                }
            } else {
                ForEach(model.library.bottles) { bottle in
                    bottleRow(bottle)
                }
            }

            if let bottle = activeBottle {
                bottleInspector(bottle)
            }

            Note("Engine manifests follow Silvex's v0 checksum-pinned format (GPL-3.0). D3DMetal requires explicit license acceptance.")
        }
        .onAppear {
            model.inputProvider = { store.library.input }
            model.refresh()
            if let b = activeBottle { model.refreshStorageSizes(for: b) }
            syncEnvDraft()
        }
        .onChange(of: model.library.selectedID) {
            if let b = activeBottle { model.refreshStorageSizes(for: b) }
            syncEnvDraft()
        }
        .sheet(isPresented: $model.manifestURLOpen) { ManifestURLSheet(model: model) }
        .sheet(isPresented: $model.createBottleOpen) { CreateBottleSheet(model: model) }
        .sheet(isPresented: $model.allotStorageOpen) {
            if let b = activeBottle { AllotStorageSheet(model: model, bottle: b) }
        }
        .sheet(isPresented: Binding(get: { model.diagnosticReport != nil }, set: { if !$0 { model.diagnosticReport = nil } })) {
            if let report = model.diagnosticReport { DiagnosticReportSheet(store: store, model: model, report: report) }
        }
        .sheet(isPresented: Binding(get: { model.logViewerText != nil }, set: { if !$0 { model.logViewerText = nil } })) {
            if let text = model.logViewerText { LogViewerSheet(store: store, model: model, text: text) }
        }
        .sheet(isPresented: Binding(get: { model.editingProgramID != nil }, set: { if !$0 { model.editingProgramID = nil } })) {
            if let b = activeBottle, let pid = model.editingProgramID,
               let prog = b.programs.first(where: { $0.id == pid }) {
                ProgramArgsSheet(model: model, bottleID: b.id, program: prog)
            }
        }
        .sheet(item: $model.pendingManifest) { manifest in ManifestConfirmSheet(model: model, manifest: manifest) }
        .alert("Silvex", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
            if let log = model.lastLog { Button(tr("Copy Details")) { store.copy(log) } }
            Button(tr("OK"), role: .cancel) {}
        } message: { Text(tr: model.problem ?? "") }
        .alert("Silvex", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(tr("OK"), role: .cancel) {}
        } message: { Text(tr: model.notice ?? "") }
    }

    private func syncEnvDraft() {
        guard let bottle = activeBottle else { envDraft = ""; dllDraft = ""; editingEnvFor = nil; return }
        if editingEnvFor != bottle.id {
            envDraft = BottleRunner.formatEnvLines(bottle.env)
            dllDraft = bottle.dllOverrides ?? ""
            editingEnvFor = bottle.id
        }
    }

    private func engineRow(_ engine: InstalledBottleEngine) -> some View {
        let renderers = engine.availableRenderers.map(\.name).joined(separator: ", ")
        let detail = "\(engine.id) · \(engine.arch) · \(renderers)"
        let inUse = model.library.bottles.contains { $0.engineID == engine.id }
        let unlicensed = engine.manifest.requiredAcceptances.first { !engine.hasAccepted($0) }
        return Row(title: engine.displayName, detail: detail) {
            if let license = unlicensed, !engine.isBuiltInSilvex {
                Button(tr("Accept D3DMetal License")) { model.acceptLicense(license, for: engine) }.glassButton()
            }
            Button(tr("Verify")) { model.verifyEngine(engine) }.glassButton()
            if !engine.isBuiltInSilvex {
                Button(tr("Remove")) { model.uninstallEngine(engine) }.glassButton().disabled(model.locked || inUse)
            }
        }
    }

    private func bottleRow(_ bottle: Bottle) -> some View {
        let on = bottle.id == activeBottle?.id
        let engineName = model.engine(for: bottle)?.displayName ?? bottle.engineID
        return Row(title: bottle.name, detail: "\(engineName) · \(bottle.renderer.name) · \(bottle.sync.name)") {
            Button(tr(on ? "Selected" : "Select")) { model.selectBottle(bottle.id) }.glassButton(blue: on)
            Button(tr("Open Folder")) { model.openPrefixInFinder(bottle) }.glassButton()
            Button(tr("Remove")) { model.deleteBottle(bottle) }.glassButton().disabled(model.locked)
        }
    }

    @ViewBuilder private func bottleInspector(_ bottle: Bottle) -> some View {
        let currentEngine = model.engine(for: bottle)
        let compatible = model.compatibleEngines(for: bottle)
        Heading(bottle.name, "slider.horizontal.3")
        Row(title: "Presets", detail: "Apply a tuned engine profile for this bottle") {
            ForEach(BottlePreset.allCases) { preset in
                Button(tr(preset.name)) { model.applyPreset(preset, to: bottle) }.glassButton().disabled(model.locked)
            }
        }
        Row(title: "Engine", detail: currentEngine.map { "\($0.id) · \($0.arch)" } ?? "Engine missing") {
            if let prev = bottle.previousEngineID, model.engines.contains(where: { $0.id == prev }) {
                Button(tr("Roll Back")) { model.rollbackEngine(for: bottle.id) }.glassButton().disabled(model.locked)
            }
            Menu {
                ForEach(compatible) { candidate in
                    Button(candidate.displayName) { model.switchEngine(for: bottle.id, to: candidate) }
                }
            } label: {
                Text(verbatim: currentEngine?.displayName ?? bottle.engineID)
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked || compatible.isEmpty)
        }
        Row(title: "Renderer", detail: bottle.renderer.detail) {
            Menu {
                ForEach(BottleRenderer.allCases) { r in
                    let state = currentEngine.map { r.availability(in: $0) } ?? .notShipped
                    Button(r.name + (state == .notShipped ? " (unavailable)" : "")) {
                        model.updateBottle(bottle.id) { $0.renderer = r }
                    }.disabled(state == .notShipped)
                }
            } label: {
                Text(verbatim: bottle.renderer.name)
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked)
        }
        Row(title: "Sync mode", detail: "Thread synchronization used inside Wine") {
            GlassPicker(Binding(
                get: { bottle.sync },
                set: { sync in model.updateBottle(bottle.id) { $0.sync = sync } }
            ), BottleSync.allCases.map { ($0, $0.name) })
        }.disabled(model.locked)
        Row(title: "Windows version", detail: "Reported to Windows installers and games") {
            Menu {
                ForEach(BottleWindowsVersion.allCases) { ver in
                    Button(ver.name) { model.updateBottle(bottle.id) { $0.windowsVersion = ver } }
                }
            } label: {
                Text(verbatim: (bottle.windowsVersion ?? .win10).name)
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked)
        }
        Row(title: "macOS Game Mode", detail: "Run through a Game Mode app wrapper for full-screen priority") {
            Toggle(tr("macOS Game Mode"), isOn: Binding(
                get: { bottle.gameMode == true },
                set: { v in model.updateBottle(bottle.id) { $0.gameMode = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)
        Row(title: "Large address aware (32-bit)", detail: "Lets 32-bit WoW64 games use up to 4 GB of RAM") {
            Toggle(tr("Large address aware (32-bit)"), isOn: Binding(
                get: { bottle.largeAddressAware ?? true },
                set: { v in model.updateBottle(bottle.id) { $0.largeAddressAware = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)
        Row(title: "Advertise AVX", detail: "Expose AVX and AVX2 instructions through Rosetta 2") {
            Toggle(tr("Advertise AVX"), isOn: Binding(
                get: { bottle.advertiseAVX ?? true },
                set: { v in model.updateBottle(bottle.id) { $0.advertiseAVX = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)

        Heading("Graphics & MetalFX", "sparkles")
        Row(title: "MetalFX upscaling", detail: "Enable MetalFX inside D3DMetal") {
            Toggle(tr("MetalFX upscaling"), isOn: Binding(
                get: { bottle.metalFX == true },
                set: { v in model.updateBottle(bottle.id) { $0.metalFX = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer != .d3dmetal)
        Row(title: "Hardware ray tracing (DXR)", detail: "Advertise DirectX Raytracing support on D3DMetal") {
            Toggle(tr("Hardware ray tracing (DXR)"), isOn: Binding(
                get: { bottle.dxr == true },
                set: { v in model.updateBottle(bottle.id) { $0.dxr = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer != .d3dmetal)
        Row(title: "Metal 4 backend", detail: "Enable D3DMetal Metal 4 path on macOS 26+") {
            Toggle(tr("Metal 4 backend"), isOn: Binding(
                get: { bottle.metal4 == true },
                set: { v in model.updateBottle(bottle.id) { $0.metal4 = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer != .d3dmetal)
        Row(title: "Metal HUD", detail: "Show Apple Metal performance HUD and D3DMetal stats") {
            Toggle(tr("Metal HUD"), isOn: Binding(
                get: { bottle.metalHUD == true },
                set: { v in model.updateBottle(bottle.id) { $0.metalHUD = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)
        Row(title: "Frame rate limit", detail: "Cap D3DMetal frame rate (0 for unlimited)") {
            Menu {
                ForEach([0, 30, 60, 90, 120, 144], id: \.self) { fps in
                    Button(fps == 0 ? tr("Unlimited") : "\(fps) FPS") {
                        model.updateBottle(bottle.id) { $0.maxFPS = fps }
                    }
                }
            } label: {
                Text(verbatim: (bottle.maxFPS ?? 0) == 0 ? tr("Unlimited") : "\(bottle.maxFPS ?? 0) FPS")
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked || bottle.renderer != .d3dmetal)
        }
        Row(title: "D3D12 fallback stub", detail: "Report D3D12 unsupported so games fall back to D3D11") {
            Toggle(tr("D3D12 fallback stub"), isOn: Binding(
                get: { bottle.d3d12Stub == true },
                set: { v in model.updateBottle(bottle.id) { $0.d3d12Stub = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer == .vkd3d)

        Heading("Display & Compatibility", "display")
        Row(title: "Retina DPI", detail: "Set Windows text and UI scaling inside this bottle") {
            Menu {
                ForEach([96, 120, 144, 192], id: \.self) { val in
                    Button("\(val) DPI (\(Int((Double(val) / 96.0) * 100))%)") {
                        model.updateBottle(bottle.id) { $0.dpi = val }
                    }
                }
            } label: {
                Text(verbatim: "\(bottle.dpi ?? 96) DPI")
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked)
        }
        Row(title: "Virtual desktop", detail: "Run Windows inside a fixed-size window") {
            Menu {
                ForEach(["", "1280x720", "1600x900", "1920x1080", "2560x1440"], id: \.self) { res in
                    Button(res.isEmpty ? tr("Off") : res) {
                        model.updateBottle(bottle.id) { $0.virtualDesktop = res }
                    }
                }
            } label: {
                Text(verbatim: (bottle.virtualDesktop ?? "").isEmpty ? tr("Off") : (bottle.virtualDesktop ?? ""))
            }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked)
        }
        Row(title: "Direct syscall shim", detail: "Fixes crashes in protected apps using int 0x2e calls") {
            Toggle(tr("Direct syscall shim"), isOn: Binding(
                get: { bottle.int2eShim == true },
                set: { v in model.updateBottle(bottle.id) { $0.int2eShim = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)
        Row(title: "Modern GPU driver version", detail: "Reports a newer NVIDIA driver so DLSS options appear on D3DMetal") {
            Toggle(tr("Modern GPU driver version"), isOn: Binding(
                get: { bottle.nvapiVersionShim == true },
                set: { v in model.updateBottle(bottle.id) { $0.nvapiVersionShim = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer != .d3dmetal)
        Row(title: "Hide Wine exports", detail: "Hide Wine helper exports from compatibility checks") {
            Toggle(tr("Hide Wine exports"), isOn: Binding(
                get: { bottle.hideWineExports ?? (store.library.input.hideWineExports != false) },
                set: { v in model.updateBottle(bottle.id) { $0.hideWineExports = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked)
        Row(title: "DLSS signature redirect", detail: "Allow MetalFX upscaling checks on D3DMetal") {
            Toggle(tr("DLSS signature redirect"), isOn: Binding(
                get: { bottle.ngxSigner ?? (store.library.input.ngxSigner != false) },
                set: { v in model.updateBottle(bottle.id) { $0.ngxSigner = v } }
            )).toggleStyle(.switch)
        }.disabled(model.locked || bottle.renderer != .d3dmetal)
        Row(title: "DLL overrides", detail: "Extra WINEDLLOVERRIDES entries (e.g. dinput8=n,b)") {
            HStack(spacing: 6) {
                TextField("dinput8=n,b", text: $dllDraft).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced)).frame(width: 210)
                Button(tr("Save")) {
                    model.updateBottle(bottle.id) { $0.dllOverrides = dllDraft.trimmingCharacters(in: .whitespacesAndNewlines) }
                    model.notice = "Saved DLL overrides."
                }.glassButton().disabled(model.locked)
            }
        }

        Heading("Tools & Diagnostics", "wrench.and.screwdriver.fill")
        Row(title: "Windows tools", detail: "Launch built-in utilities inside this bottle") {
            ForEach([BottleUtility.winecfg, .regedit, .taskmgr, .cmd, .control, .explorer]) { util in
                Button(util.name) { model.runUtility(util, in: bottle) }.glassButton().disabled(model.locked || currentEngine == nil)
            }
        }
        Row(title: "Maintenance", detail: "Refresh system files, run a one-off .exe, or inspect engine health") {
            Button(tr("Run .exe…")) { model.quickRunExecutable(in: bottle) }.glassButton().disabled(model.locked || currentEngine == nil)
            Button(tr("Refresh Prefix")) { model.refreshPrefix(bottle) }.glassButton().disabled(model.locked || currentEngine == nil)
            Button(tr("Stop Wine")) { model.killWineserver(for: bottle) }.glassButton().disabled(currentEngine == nil)
            Button(tr("Diagnostics")) { model.runDiagnostics(for: bottle) }.glassButton()
            Button(tr("Last Log")) { model.openLastLog(for: bottle) }.glassButton()
        }

        Heading("Storage", "internaldrive.fill")
        Row(
            title: "Drive C: & host disk",
            detail: "Used: \(BottleStorage.formatBytes(model.storageSizes["C"] ?? 0)) · Mac free: \(BottleStorage.formatBytes(model.hostFreeBytes()))"
        ) {
            Button(tr("Allot Storage…")) { model.allotStorageOpen = true }
                .glassButton(blue: true)
                .disabled(model.locked || model.availableLetters(for: bottle).isEmpty)
        }
        ForEach(bottle.drives ?? []) { drive in
            let mounted = BottleStorage.isMounted(drive: drive, bottleID: bottle.id, root: model.root)
            let used = BottleStorage.formatBytes(model.storageSizes[drive.normalizedLetter] ?? 0)
            let status = drive.kind == .sparsebundle ? (mounted ? "Mounted" : "Unmounted") : (mounted ? "Ready" : "Missing")
            Row(
                title: "\(drive.windowsRoot) · \(drive.label)",
                detail: "\(drive.kind.name) · \(used) of \(drive.sizeGB) GB · \(status)"
            ) {
                Button(tr("Open")) { model.revealDrive(drive, in: bottle) }.glassButton()
                if drive.kind == .sparsebundle {
                    Button(tr(mounted ? "Unmount" : "Mount")) { model.toggleMount(drive, in: bottle) }.glassButton().disabled(model.locked)
                }
                Button(tr("Remove")) {
                    model.removeDrive(drive, deleteFiles: BottleStorage.isOwned(drive: drive, bottleID: bottle.id, root: model.root), from: bottle)
                }.glassButton().disabled(model.locked)
            }
        }
        Note("Use C:\\ or an allotted drive (such as D:\\) in Windows installers. Z:\\ is macOS's read-only root folder.")

        Heading("Programs", "macwindow")
        if bottle.programs.isEmpty {
            Row(title: "No programs yet", detail: "Add a Windows .exe to run inside this bottle.") {
                Button(tr("Add Program…")) { model.pickProgram(for: bottle.id) }.glassButton(blue: true).disabled(model.locked)
            }
        } else {
            ForEach(bottle.programs) { program in
                let detail = program.arguments.isEmpty ? program.path : "\(program.path) \(program.arguments.joined(separator: " "))"
                Row(title: program.name, detail: detail) {
                    Menu {
                        Button(tr("Bottle default")) {
                            model.updateBottle(bottle.id) { b in
                                if let i = b.programs.firstIndex(where: { $0.id == program.id }) { b.programs[i].renderer = nil }
                            }
                        }
                        ForEach(BottleRenderer.allCases) { r in
                            Button(r.name) {
                                model.updateBottle(bottle.id) { b in
                                    if let i = b.programs.firstIndex(where: { $0.id == program.id }) { b.programs[i].renderer = r }
                                }
                            }
                        }
                    } label: {
                        Text(verbatim: program.renderer?.name ?? bottle.renderer.name)
                    }.menuStyle(.button).buttonStyle(GlassStyle()).disabled(model.locked)
                    Button(tr("Args")) { model.editingProgramID = program.id }.glassButton().disabled(model.locked)
                    Button(tr("Export .app")) { model.exportShortcut(for: program, in: bottle) }.glassButton().disabled(model.locked || currentEngine == nil)
                    Button(tr("Run")) { model.run(program, in: bottle) }.glassButton(blue: true).disabled(model.locked || currentEngine == nil)
                    Button(tr("Remove")) { model.removeProgram(program.id, from: bottle.id) }.glassButton().disabled(model.locked)
                }
            }
            Row(title: "Add another program", detail: "Register an .exe with this bottle") {
                Button(tr("Add Program…")) { model.pickProgram(for: bottle.id) }.glassButton().disabled(model.locked)
            }
        }

        VStack(alignment: .leading, spacing: 8) {
            Text(tr: "Environment variables").font(.system(size: 14, weight: .medium))
            Text(tr: "One KEY=VALUE entry per line").font(.system(size: 12)).foregroundStyle(Color.soft)
            TextEditor(text: $envDraft).font(.system(size: 12, design: .monospaced)).frame(height: 84).scrollContentBackground(.hidden)
                .padding(8).background(Color.ground.opacity(0.6), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                Spacer()
                Button(tr("Save Environment")) {
                    let parsed = BottleRunner.parseEnvLines(envDraft)
                    model.updateBottle(bottle.id) { $0.env = parsed }
                    model.notice = "Saved environment variables."
                }.glassButton()
            }
        }.padding(.vertical, 11).containerValue(\.isLine, true)
    }
}

private struct AllotStorageSheet: View {
    @ObservedObject var model: BottlesModel
    let bottle: Bottle
    @State private var letter = "D"
    @State private var label = "Games"
    @State private var kind: BottleDriveKind = .sparsebundle
    @State private var sizeGB = 10
    @State private var customParent: URL?

    private var freeBytes: Int64 { model.hostFreeBytes(at: customParent) }
    private var maxSafeGB: Int { max(1, Int(max(0, freeBytes - BottleStorage.reserveBytes) / 1_073_741_824)) }
    private var presets: [Int] { [2, 5, 10, 25, 50, 100, 200] }

    var body: some View {
        let letters = model.availableLetters(for: bottle)
        VStack(alignment: .leading, spacing: 14) {
            Text(tr: "Allot Storage to \(bottle.name)").font(.system(size: 18, weight: .semibold))
            Text(tr: "Adds a writable Windows drive letter inside this bottle without touching macOS system files.")
                .font(.system(size: 12)).foregroundStyle(Color.soft)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr: "Drive letter").font(.system(size: 12)).foregroundStyle(Color.soft)
                    Picker("", selection: $letter) {
                        ForEach(letters, id: \.self) { l in Text("\(l):\\").tag(l) }
                    }.labelsHidden().frame(width: 90)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr: "Label").font(.system(size: 12)).foregroundStyle(Color.soft)
                    TextField("Games", text: $label).textFieldStyle(.roundedBorder)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tr: "Drive type").font(.system(size: 12)).foregroundStyle(Color.soft)
                Picker("", selection: $kind) {
                    ForEach(BottleDriveKind.allCases) { k in Text(tr: k.name).tag(k) }
                }.pickerStyle(.segmented).labelsHidden()
                Text(tr: kind.detail).font(.system(size: 11)).foregroundStyle(Color.soft)
            }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(tr: "Storage size").font(.system(size: 12)).foregroundStyle(Color.soft)
                    Spacer()
                    Text("\(sizeGB) GB · Free on disk: \(BottleStorage.formatBytes(freeBytes))")
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.soft)
                }
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { gb in
                        Button("\(gb) GB") { sizeGB = gb }
                            .glassButton(blue: sizeGB == gb)
                            .disabled(kind == .sparsebundle && Int64(gb) * 1_073_741_824 > max(0, freeBytes - BottleStorage.reserveBytes))
                    }
                }
                HStack {
                    Slider(value: Binding(
                        get: { Double(min(sizeGB, maxSafeGB)) },
                        set: { sizeGB = max(1, Int($0.rounded())) }
                    ), in: 1...Double(max(2, min(kind == .sparsebundle ? maxSafeGB : 500, 500))), step: 1)
                    TextField("GB", value: $sizeGB, format: .number).textFieldStyle(.roundedBorder).frame(width: 68)
                }
            }
            HStack {
                Text(customParent?.path ?? "Default (Silvex Bottles Storage)")
                    .font(.system(size: 11)).foregroundStyle(Color.soft).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(tr("Choose Folder…")) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    panel.canCreateDirectories = true
                    if panel.runModal() == .OK { customParent = panel.url }
                }.glassButton()
                if customParent != nil {
                    Button(tr("Default")) { customParent = nil }.glassButton()
                }
            }
            HStack {
                Spacer()
                Button(tr("Cancel")) { model.allotStorageOpen = false }.glassButton()
                Button(tr("Create Drive")) {
                    model.allotDrive(letter: letter, label: label, kind: kind, sizeGB: sizeGB, customParent: customParent, for: bottle)
                }.glassButton(blue: true).disabled(letters.isEmpty)
            }
        }
        .padding(22).frame(width: 520).background(Color.well).foregroundStyle(Color.paper)
        .onAppear {
            if let first = letters.first, !letters.contains(letter) { letter = first }
            if kind == .sparsebundle && sizeGB > maxSafeGB { sizeGB = max(1, min(10, maxSafeGB)) }
        }
    }
}

private struct ManifestURLSheet: View {
    @ObservedObject var model: BottlesModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr: "Install Engine Manifest").font(.system(size: 18, weight: .semibold))
            Text(tr: "Paste an HTTPS, HTTP, or file URL pointing to a Silvex v0 manifest JSON.").font(.system(size: 12)).foregroundStyle(Color.soft)
            TextField("https://example.com/engine-manifest.json", text: $model.manifestURLText).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button(tr("Cancel")) { model.manifestURLOpen = false }.glassButton()
                Button(tr("Load Manifest")) { model.loadManifestFromText() }.glassButton(blue: true)
            }
        }.padding(22).frame(width: 480).background(Color.well).foregroundStyle(Color.paper)
    }
}

private struct ManifestConfirmSheet: View {
    @ObservedObject var model: BottlesModel
    let manifest: EngineManifest
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: manifest.displayName).font(.system(size: 20, weight: .bold))
            Text(verbatim: "\(manifest.id) · \(manifest.arch) · macOS \(manifest.minMacOS)+").font(.system(size: 12)).foregroundStyle(Color.soft)
            if !manifest.runs(onMacOS: EngineManifest.currentMacOS) {
                Text(tr: "This engine requires a newer macOS version than this Mac.").font(.system(size: 12, weight: .semibold)).foregroundStyle(.orange)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(manifest.orderedComponents, id: \.name) { item in
                        HStack {
                            Text(verbatim: "\(item.name) (\(item.component.kind))").font(.system(size: 13, weight: .medium))
                            Spacer()
                            Text(verbatim: String(item.component.sha256.prefix(12)) + "…").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.soft)
                        }
                    }
                }
            }.frame(maxHeight: 160)
            ForEach(manifest.requiredAcceptances, id: \.self) { license in
                Toggle(isOn: Binding(
                    get: { model.acceptedDraft.contains(license) },
                    set: { if $0 { model.acceptedDraft.insert(license) } else { model.acceptedDraft.remove(license) } }
                )) {
                    Text(verbatim: "Accept \(license)").font(.system(size: 12))
                }
            }
            Toggle(tr("Include optional components"), isOn: $model.includeOptional).font(.system(size: 12))
            HStack {
                Spacer()
                Button(tr("Cancel")) { model.pendingManifest = nil }.glassButton()
                Button(tr("Install Engine")) { model.installPendingManifest() }.glassButton(blue: true)
                    .disabled(!manifest.runs(onMacOS: EngineManifest.currentMacOS))
            }
        }.padding(22).frame(width: 500).background(Color.well).foregroundStyle(Color.paper)
    }
}

private struct CreateBottleSheet: View {
    @ObservedObject var model: BottlesModel
    @LocalState private var name = ""
    @LocalState private var engineID = ""
    @LocalState private var renderer: BottleRenderer = .dxmt
    @LocalState private var sync: BottleSync = .msync

    var body: some View {
        let chosenEngine = model.engines.first { $0.id == engineID } ?? model.engines.first
        VStack(alignment: .leading, spacing: 14) {
            Text(tr: "New Bottle").font(.system(size: 18, weight: .semibold))
            TextField(tr("Bottle name"), text: $name).textFieldStyle(.roundedBorder)
            if !model.engines.isEmpty {
                HStack {
                    Text(tr: "Engine").frame(width: 84, alignment: .leading)
                    Picker("", selection: Binding(
                        get: { chosenEngine?.id ?? "" },
                        set: { newID in
                            engineID = newID
                            if let e = model.engines.first(where: { $0.id == newID }),
                               renderer.availability(in: e) == .notShipped {
                                renderer = e.availableRenderers.first ?? .wined3d
                            }
                        }
                    )) {
                        ForEach(model.engines) { e in Text(verbatim: e.displayName).tag(e.id) }
                    }.labelsHidden()
                }
                HStack {
                    Text(tr: "Renderer").frame(width: 84, alignment: .leading)
                    Picker("", selection: $renderer) {
                        ForEach(chosenEngine?.availableRenderers ?? [.wined3d]) { r in Text(verbatim: r.name).tag(r) }
                    }.labelsHidden()
                }
                HStack {
                    Text(tr: "Sync mode").frame(width: 84, alignment: .leading)
                    Picker("", selection: $sync) {
                        ForEach(BottleSync.allCases) { s in Text(verbatim: s.name).tag(s) }
                    }.labelsHidden()
                }
            }
            HStack {
                Spacer()
                Button(tr("Cancel")) { model.createBottleOpen = false }.glassButton()
                Button(tr("Create")) {
                    guard let engine = chosenEngine else { return }
                    model.createBottle(name: name, engineID: engine.id, renderer: renderer, sync: sync)
                }.glassButton(blue: true).disabled(chosenEngine == nil || name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 440).background(Color.well).foregroundStyle(Color.paper)
        .onAppear {
            if let first = model.engines.first {
                engineID = first.id
                renderer = first.availableRenderers.first ?? .wined3d
            }
        }
    }
}

private struct DiagnosticReportSheet: View {
    @ObservedObject var store: Store
    @ObservedObject var model: BottlesModel
    let report: BottleDiagnosticReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr: "Diagnostics").font(.system(size: 18, weight: .semibold))
            Text(verbatim: report.summary).font(.system(size: 12)).foregroundStyle(Color.soft)
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(report.items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 8) {
                            Text(verbatim: item.status.rawValue)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(item.status == .ok ? Color.green.opacity(0.22) : (item.status == .warn ? Color.orange.opacity(0.22) : Color.red.opacity(0.22)),
                                            in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .frame(width: 66, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(verbatim: item.label).font(.system(size: 12, weight: .semibold))
                                Text(verbatim: item.detail).font(.system(size: 11)).foregroundStyle(Color.soft)
                            }
                            Spacer()
                        }
                    }
                    if let pad = report.controllersJSON, !pad.isEmpty {
                        Divider().padding(.vertical, 4)
                        Text(verbatim: pad).font(.system(size: 10, design: .monospaced)).foregroundStyle(Color.soft).textSelection(.enabled)
                    }
                }
            }.frame(maxHeight: 320)
            HStack {
                Button(tr("Copy Report")) { store.copy(report.formattedText) }.glassButton()
                Spacer()
                Button(tr("Close")) { model.diagnosticReport = nil }.glassButton(blue: true)
            }
        }.padding(22).frame(width: 560).background(Color.well).foregroundStyle(Color.paper)
    }
}

private struct LogViewerSheet: View {
    @ObservedObject var store: Store
    @ObservedObject var model: BottlesModel
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(tr: "Last Log").font(.system(size: 18, weight: .semibold))
            ScrollView {
                Text(verbatim: text)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(height: 320)
            .background(Color.ground.opacity(0.7), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack {
                Button(tr("Copy Details")) { store.copy(text) }.glassButton()
                Spacer()
                Button(tr("Close")) { model.logViewerText = nil }.glassButton(blue: true)
            }
        }.padding(22).frame(width: 620).background(Color.well).foregroundStyle(Color.paper)
    }
}

private struct ProgramArgsSheet: View {
    @ObservedObject var model: BottlesModel
    let bottleID: UUID
    let program: BottleProgram
    @LocalState private var argsText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: program.name).font(.system(size: 18, weight: .semibold))
            Text(tr: "Launch arguments passed to this program (e.g. -dx11 -windowed).").font(.system(size: 12)).foregroundStyle(Color.soft)
            TextField("-dx11 -windowed", text: $argsText).textFieldStyle(.roundedBorder).font(.system(size: 12, design: .monospaced))
            HStack {
                Spacer()
                Button(tr("Cancel")) { model.editingProgramID = nil }.glassButton()
                Button(tr("Save")) {
                    model.updateProgramArguments(argsText, programID: program.id, bottleID: bottleID)
                    model.editingProgramID = nil
                }.glassButton(blue: true)
            }
        }
        .padding(22).frame(width: 480).background(Color.well).foregroundStyle(Color.paper)
        .onAppear { argsText = program.arguments.joined(separator: " ") }
    }
}
