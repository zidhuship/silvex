// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct BottlesPage: View {
    @ObservedObject var store: Store
    @ObservedObject var model: BottlesModel
    @LocalState private var envDraft = ""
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
                Row(title: "No engines installed", detail: "Install a Highball-compatible engine manifest JSON file or finish Setup.") {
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

            Note("Engine manifests follow Highball's v0 checksum-pinned format (GPL-3.0). D3DMetal requires explicit license acceptance.")
        }
        .onAppear { model.refresh(); syncEnvDraft() }
        .onChange(of: model.library.selectedID) { syncEnvDraft() }
        .sheet(isPresented: $model.manifestURLOpen) { ManifestURLSheet(model: model) }
        .sheet(isPresented: $model.createBottleOpen) { CreateBottleSheet(model: model) }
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
        guard let bottle = activeBottle else { envDraft = ""; editingEnvFor = nil; return }
        if editingEnvFor != bottle.id {
            envDraft = BottleRunner.formatEnvLines(bottle.env)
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
        Row(title: "Prefix maintenance", detail: "Run wineboot to initialize or update Windows system files") {
            Button(tr("Refresh Prefix")) { model.refreshPrefix(bottle) }.glassButton().disabled(model.locked || currentEngine == nil)
        }

        Heading("Programs", "macwindow")
        if bottle.programs.isEmpty {
            Row(title: "No programs yet", detail: "Add a Windows .exe to run inside this bottle.") {
                Button(tr("Add Program…")) { model.pickProgram(for: bottle.id) }.glassButton(blue: true).disabled(model.locked)
            }
        } else {
            ForEach(bottle.programs) { program in
                Row(title: program.name, detail: program.path) {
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

private struct ManifestURLSheet: View {
    @ObservedObject var model: BottlesModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr: "Install Engine Manifest").font(.system(size: 18, weight: .semibold))
            Text(tr: "Paste an HTTPS, HTTP, or file URL pointing to a Highball v0 manifest JSON.").font(.system(size: 12)).foregroundStyle(Color.soft)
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
