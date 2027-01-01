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
        for drive in bottle.drives ?? [] {
            try? BottleStorage.unmount(drive: drive, bottleID: bottle.id, root: root)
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
        inputSettings: InputSettings = InputSettings(),
        mountDrives: Bool = true,
        root: URL = BottleLibrary.defaultRoot
    ) throws -> BottleLaunchSpec {
        try BottleEngineStore.verifyIntegrity(of: engine)
        let prefix = prefixURL(for: bottle, root: root)
        if mountDrives, let drives = bottle.drives, !drives.isEmpty {
            try BottleStorage.ensureMounted(drives: drives, bottleID: bottle.id, in: prefix, root: root)
        }
        let renderer = rendererOverride ?? bottle.renderer
        var env = ProcessInfo.processInfo.environment.filter { ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"].contains($0.key) }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["WINEPREFIX"] = prefix.path
        env["WINEDEBUG"] = "-all"
        env["WINEARCH"] = "win64"
        env["ROSETTA_ADVERTISE_AVX"] = (bottle.advertiseAVX ?? true) ? "1" : "0"
        if bottle.largeAddressAware ?? true {
            env["WINE_LARGE_ADDRESS_AWARE"] = "1"
        }
        env["SVX_GAME_MODE"] = "1"
        // Unified Silvex controller & SDL2 HIDAPI configuration
        let bg = (inputSettings.backgroundInput ?? true) ? "1" : "0"
        env["SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS"] = bg
        if inputSettings.compatMode == true {
            env["SDL_JOYSTICK_HIDAPI"] = "0"
        } else {
            env["SDL_JOYSTICK_HIDAPI"] = "1"
            for driver in ["PS3", "PS4", "PS5", "SWITCH", "JOY_CONS", "COMBINE_JOY_CONS", "GAMECUBE", "STADIA", "LUNA", "XBOX"] {
                env["SDL_JOYSTICK_HIDAPI_\(driver)"] = "1"
            }
        }
        env["SDL_GAMECONTROLLER_USE_BUTTON_LABELS"] = (inputSettings.nintendoLabels == true) ? "1" : "0"
        if inputSettings.hideDuplicateXInput == true {
            env["SDL_GAMECONTROLLER_IGNORE_DEVICES"] = "0x05AC/0x0004"
        }
        env["SVX_SDL_REPORT_MS"] = String(min(16, max(0, inputSettings.sdlReportMs ?? 4)))
        let ngxEnabled = bottle.ngxSigner ?? (inputSettings.ngxSigner != false)
        if renderer == .d3dmetal && ngxEnabled {
            env["SVX_NGX_SIGNER"] = "1"
        }
        let hideExports = bottle.hideWineExports ?? (inputSettings.hideWineExports != false)
        if hideExports {
            env["SVX_HIDE_WINE_EXPORTS"] = "1"
        }
        // D3DMetal / MetalFX / HUD tuning
        if renderer == .d3dmetal {
            if bottle.metalFX == true { env["D3DM_ENABLE_METALFX"] = "1" }
            if bottle.dxr == true { env["D3DM_SUPPORT_DXR"] = "1" }
            if bottle.metal4 == true { env["D3DM_MTL4"] = "1" }
            if let fps = bottle.maxFPS, fps > 0 { env["D3DM_MAX_FPS"] = String(fps) }
        }
        if bottle.metalHUD == true {
            env["MTL_HUD_ENABLED"] = "1"
            if renderer == .d3dmetal { env["D3DM_SHOW_HUD_STATS"] = "1" }
        }
        env.merge(bottle.sync.environment) { _, new in new }
        if let baseEnv = engine.manifest.baseEnv { env.merge(baseEnv) { _, new in new } }
        let rendererEnv = try renderer.environment(engine: engine, bottlePrefix: prefix)
        env.merge(rendererEnv) { _, new in new }
        env.merge(bottle.env) { _, new in new }
        env.merge(programEnv) { _, new in new }
        if let userOverrides = bottle.dllOverrides?.trimmingCharacters(in: .whitespacesAndNewlines), !userOverrides.isEmpty {
            env["WINEDLLOVERRIDES"] = mergeDllOverrides(base: env["WINEDLLOVERRIDES"], extra: userOverrides)
        }
        if mountDrives {
            syncWineBusUserReg(prefix: prefix, env: env)
            ensureWineBusRegistry(prefix: prefix, wine: engine.wineBinary, env: env)
            ensurePrefixCompatRegistry(bottle: bottle, prefix: prefix, wine: engine.wineBinary, env: env)
            stageOptionalShims(bottle: bottle, renderer: renderer, engine: engine, prefix: prefix, env: &env)
        }
        let finalArgs = wrapVirtualDesktop(arguments: arguments, desktop: bottle.virtualDesktop)
        let executable: URL
        if mountDrives, bottle.gameMode == true {
            executable = BottleGameApp.ensureGameModeLoader(for: engine.wineBinary, name: bottle.name, root: root)
        } else {
            executable = engine.wineBinary
        }
        return BottleLaunchSpec(
            executable: executable,
            arguments: finalArgs,
            environment: env,
            workingDirectory: workingDirectory ?? prefix
        )
    }

    static let managedWineBusVars = [
        "SDL_JOYSTICK_ALLOW_BACKGROUND_EVENTS", "SDL_JOYSTICK_HIDAPI",
        "SDL_JOYSTICK_HIDAPI_PS4", "SDL_JOYSTICK_HIDAPI_PS5", "SDL_JOYSTICK_HIDAPI_PS3",
        "SDL_JOYSTICK_HIDAPI_SWITCH", "SDL_JOYSTICK_HIDAPI_JOY_CONS",
        "SDL_JOYSTICK_HIDAPI_COMBINE_JOY_CONS", "SDL_JOYSTICK_HIDAPI_GAMECUBE",
        "SDL_JOYSTICK_HIDAPI_STADIA", "SDL_JOYSTICK_HIDAPI_LUNA", "SDL_JOYSTICK_HIDAPI_XBOX",
        "SDL_JOYSTICK_HIDAPI_PS4_RUMBLE", "SDL_JOYSTICK_HIDAPI_PS5_RUMBLE",
        "SDL_GAMECONTROLLER_USE_BUTTON_LABELS", "SDL_GAMECONTROLLER_IGNORE_DEVICES",
        "SVX_SDL_REPORT_MS"
    ]

    /// Atomically mirrors managed SDL2 controller variables into `<prefix>/user.reg` `[Environment]`
    /// as `__CX_UNIX_<VAR>` so Wine's background `winedevice.exe` (`winebus.so`) inherits them.
    static func syncWineBusUserReg(prefix: URL, env: [String: String]) {
        let reg = prefix.appendingPathComponent("user.reg")
        guard let raw = try? Data(contentsOf: reg),
              let text = String(data: raw, encoding: .utf8) else { return }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.first == "WINE REGISTRY Version 2" else { return }

        func esc(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        var desired = [String: String?]()
        var order = [String]()
        for name in managedWineBusVars {
            let key = "__CX_UNIX_\(name)"
            let lower = key.lowercased()
            if let val = env[name], !val.isEmpty {
                desired[lower] = "\"\(key)\"=\"\(esc(val))\""
            } else {
                desired[lower] = nil
            }
            order.append(lower)
        }

        var out = [String]()
        var curSection: String?
        var handled = false
        var pending = [String: String?]()

        func flushPending() {
            guard !pending.isEmpty else { return }
            var blanks = [String]()
            while out.last == "" { blanks.append(out.removeLast()) }
            for key in order {
                if let entry = pending.removeValue(forKey: key), let line = entry {
                    out.append(line)
                }
            }
            out.append(contentsOf: blanks.reversed())
        }

        for line in lines {
            if line.hasPrefix("["), let close = line.lastIndex(of: "]") {
                flushPending()
                let inside = String(line[line.index(after: line.startIndex)..<close])
                curSection = inside.replacingOccurrences(of: "\\\\", with: "\\").lowercased()
                out.append(line)
                if curSection == "environment" && !handled {
                    handled = true
                    pending = desired
                }
                continue
            }
            if curSection == "environment", line.hasPrefix("\""),
               let eq = line.range(of: "\"=") {
                let key = String(line[line.index(after: line.startIndex)..<eq.lowerBound]).lowercased()
                if let entry = pending.removeValue(forKey: key) {
                    if let replacement = entry { out.append(replacement) }
                    continue
                }
                if handled && desired.keys.contains(key) { continue }
            }
            out.append(line)
        }
        flushPending()
        if !handled {
            let adds = order.compactMap { desired[$0] ?? nil }
            if !adds.isEmpty {
                if out.last != "" { out.append("") }
                out.append("[Environment] \(Int(Date().timeIntervalSince1970))")
                out.append(contentsOf: adds)
                out.append("")
            }
        }
        let updated = out.joined(separator: "\n")
        guard let next = updated.data(using: .utf8), next != raw else { return }
        try? next.write(to: reg, options: .atomic)
    }

    /// Configures WineBus SDL2 + Sony/Nintendo Hidraw overrides in a single batched UTF-16 `regedit /S` call.
    static func ensureWineBusRegistry(prefix: URL, wine: URL, env: [String: String]) {
        let fm = FileManager.default
        let marker = prefix.appendingPathComponent(".silvex-winebus-v1")
        guard fm.fileExists(atPath: prefix.appendingPathComponent("system.reg").path),
              !fm.fileExists(atPath: marker.path),
              fm.isExecutableFile(atPath: wine.path) else { return }

        let devs = [
            "054c/0268", "054c/05c4", "054c/05c5", "054c/09cc", "054c/0ba0", "054c/0ce6", "054c/0df2",
            "057e/0337", "057e/2006", "057e/2007", "057e/2008", "057e/2009", "057e/200e"
        ]
        var lines = [
            "Windows Registry Editor Version 5.00", "",
            "[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\WineBus]",
            "\"Enable SDL\"=dword:00000001",
            "\"DisableHidraw\"=dword:00000001",
            "\"Map Controllers\"=dword:00000001", ""
        ]
        for dev in devs {
            lines.append("[HKEY_LOCAL_MACHINE\\System\\CurrentControlSet\\Services\\WineBus\\Devices\\\(dev)]")
            lines.append("\"Hidraw\"=dword:00000000")
            lines.append("")
        }
        let tempReg = FileManager.default.temporaryDirectory.appendingPathComponent("svx-winebus-\(UUID().uuidString).reg")
        guard let utf16 = lines.joined(separator: "\r\n").data(using: .utf16) else { return }
        defer { try? fm.removeItem(at: tempReg) }
        guard (try? utf16.write(to: tempReg, options: .atomic)) != nil else { return }
        let task = Process()
        task.executableURL = wine
        let winPath = "Z:" + tempReg.path.replacingOccurrences(of: "/", with: "\\")
        task.arguments = ["regedit", "/S", winPath]
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        if (try? task.run()) != nil {
            task.waitUntilExit()
            if task.terminationStatus == 0 {
                try? "1\n".data(using: .utf8)?.write(to: marker, options: .atomic)
            }
        }
    }

    /// Returns true if the PE file carries Wine's builtin or placeholder mark at offset `0x40..0x60`.
    static func isWineBuiltinDLL(_ url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        guard let head = try? fh.read(upToCount: 0x80), head.count >= 0x58 else { return false }
        let mark = head.subdata(in: 0x40..<0x60)
        return mark.range(of: Data("Wine builtin DLL".utf8)) != nil
            || mark.range(of: Data("Wine placeholder DLL".utf8)) != nil
    }

    /// Stages opt-in Silvex compatibility shims (`int2e-shim`, `nvapi-shim`) into `system32`,
    /// replacing only Wine builtin/placeholder DLLs (never clobbering user-supplied DLLs) and
    /// restoring the engine's builtin copy when turned off.
    static func stageOptionalShims(
        bottle: Bottle,
        renderer: BottleRenderer,
        engine: InstalledBottleEngine,
        prefix: URL,
        env: inout [String: String]
    ) {
        let fm = FileManager.default
        let sys32 = prefix.appendingPathComponent("drive_c/windows/system32", isDirectory: true)
        guard fm.fileExists(atPath: sys32.path) else { return }
        let shimsRoot = engine.root.appendingPathComponent("target/shims", isDirectory: true)
        let wineWin64 = engine.root.appendingPathComponent("target/wine-cx/lib/wine/x86_64-windows", isDirectory: true)
        var overrides = [String]()

        // 1) int 0x2e syscall forwarding proxy (version.dll)
        let int2eSrc = shimsRoot.appendingPathComponent("int2e-shim/version.dll")
        let int2eDst = sys32.appendingPathComponent("version.dll")
        let builtinVersion = wineWin64.appendingPathComponent("version.dll")
        let int2eMarker = Data("silvex-int2e: ".utf8)
        let isOurInt2e = (try? Data(contentsOf: int2eDst))?.range(of: int2eMarker) != nil
        if bottle.int2eShim == true, fm.fileExists(atPath: int2eSrc.path) {
            if !fm.fileExists(atPath: int2eDst.path) || isOurInt2e || isWineBuiltinDLL(int2eDst) {
                try? fm.removeItem(at: int2eDst)
                try? fm.copyItem(at: int2eSrc, to: int2eDst)
                overrides.append("version=n,b")
            }
        } else if isOurInt2e {
            try? fm.removeItem(at: int2eDst)
            if fm.fileExists(atPath: builtinVersion.path) {
                try? fm.copyItem(at: builtinVersion, to: int2eDst)
            }
        }

        // 2) NVAPI driver version shim (nvapi64.dll -> nvapi.dll) for D3DMetal DLSS->MetalFX
        let nvapiSrc = shimsRoot.appendingPathComponent("nvapi-shim/nvapi64.dll")
        let nvapiDst = sys32.appendingPathComponent("nvapi64.dll")
        let nvapiAlias = sys32.appendingPathComponent("nvapi.dll")
        let appleNvapi = wineWin64.appendingPathComponent("nvapi64.dll")
        let isOurNvapi = (try? Data(contentsOf: nvapiDst))?.range(of: Data("SVX_NVAPI_DRIVER".utf8)) != nil
        if renderer == .d3dmetal && bottle.nvapiVersionShim == true,
           fm.fileExists(atPath: nvapiSrc.path), fm.fileExists(atPath: appleNvapi.path) {
            if !fm.fileExists(atPath: nvapiAlias.path) {
                try? fm.copyItem(at: appleNvapi, to: nvapiAlias)
            }
            if !fm.fileExists(atPath: nvapiDst.path) || isOurNvapi || isWineBuiltinDLL(nvapiDst) {
                try? fm.removeItem(at: nvapiDst)
                try? fm.copyItem(at: nvapiSrc, to: nvapiDst)
                overrides.append("nvapi64=n,b")
            }
        } else if isOurNvapi {
            try? fm.removeItem(at: nvapiDst)
            if fm.fileExists(atPath: appleNvapi.path) {
                try? fm.copyItem(at: appleNvapi, to: nvapiDst)
                if let aliasData = try? Data(contentsOf: nvapiAlias),
                   let appleData = try? Data(contentsOf: appleNvapi),
                   aliasData == appleData {
                    try? fm.removeItem(at: nvapiAlias)
                }
            }
        }

        // 3) D3D12 fallback stub (d3d12.dll) so games fall back cleanly to D3D11/DXMT.
        let d3d12Src = shimsRoot.appendingPathComponent("d3d12-stub/d3d12.dll")
        let d3d12Dst = sys32.appendingPathComponent("d3d12.dll")
        let builtinD3d12 = wineWin64.appendingPathComponent("d3d12.dll")
        let d3d12Marker = Data("silvex-d3d12-stub".utf8)
        let isOurD3d12 = (try? Data(contentsOf: d3d12Dst))?.range(of: d3d12Marker) != nil
        if bottle.d3d12Stub == true && renderer != .vkd3d, fm.fileExists(atPath: d3d12Src.path) {
            if !fm.fileExists(atPath: d3d12Dst.path) || isOurD3d12 || isWineBuiltinDLL(d3d12Dst) {
                try? fm.removeItem(at: d3d12Dst)
                try? fm.copyItem(at: d3d12Src, to: d3d12Dst)
                overrides.append("d3d12=n,b")
            }
        } else if isOurD3d12 {
            try? fm.removeItem(at: d3d12Dst)
            if fm.fileExists(atPath: builtinD3d12.path) {
                try? fm.copyItem(at: builtinD3d12, to: d3d12Dst)
            }
        }

        if !overrides.isEmpty {
            let joined = overrides.joined(separator: ";")
            env["WINEDLLOVERRIDES"] = mergeDllOverrides(base: env["WINEDLLOVERRIDES"], extra: joined)
        }
    }

    /// Merges semicolon-delimited `WINEDLLOVERRIDES` strings, removing duplicate DLL keys so `extra` wins.
    static func mergeDllOverrides(base: String?, extra: String) -> String {
        func entries(_ raw: String?) -> [(keys: [String], value: String)] {
            guard let raw else { return [] }
            return raw.split(separator: ";").compactMap { part in
                let trimmed = part.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty, let eq = trimmed.firstIndex(of: "=") else { return nil }
                let keyList = trimmed[..<eq].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
                let value = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                return keyList.isEmpty ? nil : (keyList, value)
            }
        }
        let extraEntries = entries(extra)
        let extraKeys = Set(extraEntries.flatMap(\.keys))
        var out = [String]()
        for item in extraEntries {
            out.append("\(item.keys.joined(separator: ","))=\(item.value)")
        }
        for item in entries(base) {
            let kept = item.keys.filter { !extraKeys.contains($0) }
            if !kept.isEmpty {
                out.append("\(kept.joined(separator: ","))=\(item.value)")
            }
        }
        return out.joined(separator: ";")
    }

    /// Wraps Wine arguments in a virtual desktop when `desktop` is formatted as `WxH` (e.g. `1280x720`).
    static func wrapVirtualDesktop(arguments: [String], desktop: String?) -> [String] {
        guard let raw = desktop?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return arguments }
        let parts = raw.lowercased().split(separator: "x")
        guard parts.count == 2,
              let w = Int(parts[0]), let h = Int(parts[1]),
              (640...7680).contains(w), (480...4320).contains(h) else {
            return arguments
        }
        let skip = Set(["wineboot", "regedit", "winecfg", "taskmgr", "control", "uninstaller", "wineconsole", "explorer"])
        if let first = arguments.first?.lowercased(), skip.contains(first) { return arguments }
        return ["explorer", "/desktop=Silvex,\(w)x\(h)"] + arguments
    }

    /// Applies Windows version (`win11`–`win7`) and Retina DPI (`LogPixels`) in one batched UTF-16 `regedit /S`.
    static func ensurePrefixCompatRegistry(bottle: Bottle, prefix: URL, wine: URL, env: [String: String]) {
        let fm = FileManager.default
        guard bottle.windowsVersion != nil || bottle.dpi != nil else { return }
        guard fm.fileExists(atPath: prefix.appendingPathComponent("system.reg").path),
              fm.isExecutableFile(atPath: wine.path) else { return }
        let ver = bottle.windowsVersion ?? .win10
        let dpi = min(240, max(96, bottle.dpi ?? 96))
        let stamp = "\(ver.rawValue)|\(dpi)\n"
        let marker = prefix.appendingPathComponent(".silvex-compat-v1")
        if (try? String(contentsOf: marker, encoding: .utf8)) == stamp { return }

        var lines = ["Windows Registry Editor Version 5.00", ""]
        if bottle.windowsVersion != nil {
            let majorHex = String(format: "%08x", ver.major)
            let minorHex = String(format: "%08x", ver.minor)
            lines.append("[HKEY_LOCAL_MACHINE\\Software\\Microsoft\\Windows NT\\CurrentVersion]")
            lines.append("\"CurrentVersion\"=\"\(ver.currentVersion)\"")
            lines.append("\"CurrentBuild\"=\"\(ver.currentBuild)\"")
            lines.append("\"CurrentBuildNumber\"=\"\(ver.currentBuild)\"")
            lines.append("\"ProductName\"=\"\(ver.productName)\"")
            lines.append("\"CurrentMajorVersionNumber\"=dword:\(majorHex)")
            lines.append("\"CurrentMinorVersionNumber\"=dword:\(minorHex)")
            lines.append("")
            lines.append("[HKEY_CURRENT_USER\\Software\\Wine]")
            lines.append("\"Version\"=\"\(ver.rawValue)\"")
            lines.append("")
        }
        if bottle.dpi != nil {
            let dpiHex = String(format: "%08x", dpi)
            lines.append("[HKEY_CURRENT_USER\\Control Panel\\Desktop]")
            lines.append("\"LogPixels\"=dword:\(dpiHex)")
            lines.append("[HKEY_CURRENT_USER\\Software\\Wine\\Fonts]")
            lines.append("\"LogPixels\"=dword:\(dpiHex)")
            lines.append("")
        }

        let tempReg = FileManager.default.temporaryDirectory.appendingPathComponent("svx-compat-\(UUID().uuidString).reg")
        guard let utf16 = lines.joined(separator: "\r\n").data(using: .utf16) else { return }
        defer { try? fm.removeItem(at: tempReg) }
        guard (try? utf16.write(to: tempReg, options: .atomic)) != nil else { return }
        let task = Process()
        task.executableURL = wine
        task.arguments = ["regedit", "/S", "Z:" + tempReg.path.replacingOccurrences(of: "/", with: "\\")]
        task.environment = env
        task.standardInput = FileHandle.nullDevice
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        if (try? task.run()) != nil {
            task.waitUntilExit()
            if task.terminationStatus == 0 {
                try? stamp.data(using: .utf8)?.write(to: marker, options: .atomic)
            }
        }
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
