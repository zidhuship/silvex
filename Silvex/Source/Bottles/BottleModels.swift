// SPDX-License-Identifier: GPL-3.0-or-later
// Bottle & renderer models for Silvex Bottles.
import Foundation

/// Graphics backend applied to a general Windows bottle (or overridden per program).
enum BottleRenderer: String, Codable, CaseIterable, Hashable, Identifiable {
    case dxmt, d3dmetal, dxvk, vkd3d, wined3d
    var id: String { rawValue }
    var name: String {
        switch self {
        case .dxmt: "DXMT"
        case .d3dmetal: "D3DMetal"
        case .dxvk: "DXVK"
        case .vkd3d: "VKD3D"
        case .wined3d: "WineD3D"
        }
    }
    var detail: String {
        switch self {
        case .dxmt: "Direct3D 10/11 over Metal"
        case .d3dmetal: "Apple Direct3D 11/12 over Metal (requires license acceptance)"
        case .dxvk: "Direct3D 9/10/11 over Vulkan and MoltenVK"
        case .vkd3d: "Direct3D 12 over Vulkan and MoltenVK"
        case .wined3d: "Wine built-in graphics (compatibility fallback)"
        }
    }
    var servesDirect3D12: Bool { self == .d3dmetal || self == .vkd3d }

    enum Availability: Equatable {
        case available
        case needsLicense(String)
        case notShipped
    }

    func availability(in engine: InstalledBottleEngine) -> Availability {
        if self == .wined3d { return .available }
        if engine.isBuiltInSilvex {
            return self == .d3dmetal ? (engine.hasD3DMetal ? .available : .notShipped) : .notShipped
        }
        guard engine.rendererDir(rawValue) != nil else { return .notShipped }
        if self == .d3dmetal {
            if let acceptance = engine.manifest.components["d3dmetal"]?.acceptance,
               !acceptance.isEmpty,
               !engine.hasAccepted(acceptance) {
                return .needsLicense(acceptance)
            }
        }
        return .available
    }

    /// Computes launch environment variables contributed by this renderer overlay.
    func environment(engine: InstalledBottleEngine, bottlePrefix: URL) throws -> [String: String] {
        var env = [String: String]()
        switch self {
        case .wined3d:
            return env
        case .dxmt:
            if engine.isBuiltInSilvex { throw Problem("DXMT is not included in this engine.") }
            guard let dir = engine.rendererDir("dxmt") else { throw Problem("DXMT is not included in engine \(engine.id).") }
            env["WINEDLLPATH_PREPEND"] = Self.withD9VK(dir.appendingPathComponent("wine").path, engine: engine)
        case .d3dmetal:
            if engine.isBuiltInSilvex {
                guard engine.hasD3DMetal else { throw Problem("Apple's D3DMetal is missing from Silvex's built-in engine.") }
                let external = engine.root.appendingPathComponent("target/wine-cx/lib/external").path
                env["CX_D3DMETALPATH"] = external
                env["DYLD_FALLBACK_LIBRARY_PATH"] = external
                env["DYLD_FALLBACK_FRAMEWORK_PATH"] = external
                return env
            }
            if case .needsLicense(let license) = availability(in: engine) {
                throw Problem("Accept license '\(license)' for engine \(engine.id) before using D3DMetal.")
            }
            guard let dir = engine.rendererDir("d3dmetal") else { throw Problem("D3DMetal is not included in engine \(engine.id).") }
            let external = dir.appendingPathComponent("external").path
            var overlays = [dir.appendingPathComponent("wine").path]
            // D3DMetal is 64-bit only, so 32-bit D3D10/11 falls through to DXMT when present.
            if let dxmt = engine.rendererDir("dxmt") { overlays.append(dxmt.appendingPathComponent("wine").path) }
            env["WINEDLLPATH_PREPEND"] = Self.withD9VK(overlays.joined(separator: ":"), engine: engine)
            env["CX_D3DMETALPATH"] = external
            env["DYLD_FALLBACK_LIBRARY_PATH"] = external
            env["DYLD_FALLBACK_FRAMEWORK_PATH"] = external
        case .dxvk:
            if engine.isBuiltInSilvex { throw Problem("DXVK is not included in this engine.") }
            guard let dxvk = engine.rendererDir("dxvk") else { throw Problem("DXVK is not included in engine \(engine.id).") }
            if let d9vk = engine.rendererDir("d9vk") {
                env["WINEDLLPATH_PREPEND"] = [d9vk.appendingPathComponent("wine").path, dxvk.appendingPathComponent("wine").path].joined(separator: ":")
                env["WINEDLLOVERRIDES"] = "dxgi,d3d9,d3d10core,d3d11=n,b"
            } else if engine.manifest.direct3D9UsesWined3d {
                env["WINEDLLPATH_PREPEND"] = dxvk.appendingPathComponent("wine").path
                env["WINEDLLOVERRIDES"] = "dxgi,d3d10core,d3d11=n,b"
            } else {
                throw Problem("DXVK requires the d9vk overlay for Direct3D 9 in engine \(engine.id).")
            }
        case .vkd3d:
            if engine.isBuiltInSilvex { throw Problem("VKD3D is not included in this engine.") }
            guard let dir = engine.rendererDir("vkd3d") else { throw Problem("VKD3D is not included in engine \(engine.id).") }
            env["WINEDLLPATH_PREPEND"] = Self.withD9VK(dir.appendingPathComponent("wine").path, engine: engine)
            env["WINEDLLOVERRIDES"] = "dxgi,d3d11,d3d10core,d3d12,d3d12core=n,b"
            env["VKD3D_RELAX_DEVICE_CAPS"] = "1"
            env["DXVK_RELAX_FEATURES"] = "1"
            env["VKD3D_FEATURE_LEVEL"] = "12_0"
            env["VKD3D_SHADER_MODEL"] = "6_6"
            let cacheFolder = bottlePrefix.appendingPathComponent("drive_c/silvex-vkd3d-cache/\(engine.id)", isDirectory: true)
            env["VKD3D_SHADER_CACHE_PATH"] = "C:\\silvex-vkd3d-cache\\\(engine.id)"
            try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        }
        return env
    }

    private static func withD9VK(_ path: String, engine: InstalledBottleEngine) -> String {
        if engine.manifest.direct3D9UsesWined3d { return path }
        guard let d9vk = engine.rendererDir("d9vk") else { return path }
        return path + ":" + d9vk.appendingPathComponent("wine").path
    }
}

/// Synchronization backend for a Wine prefix.
enum BottleSync: String, Codable, CaseIterable, Hashable, Identifiable {
    case msync, esync, none
    var id: String { rawValue }
    var name: String {
        switch self {
        case .msync: "msync"
        case .esync: "esync"
        case .none: "Off"
        }
    }
    var environment: [String: String] {
        switch self {
        case .msync: ["WINEMSYNC": "1", "WINEESYNC": "0"]
        case .esync: ["WINEMSYNC": "0", "WINEESYNC": "1"]
        case .none: ["WINEMSYNC": "0", "WINEESYNC": "0"]
        }
    }
}

/// A Windows executable registered inside a bottle.
struct BottleProgram: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var path: String
    var arguments: [String] = []
    var renderer: BottleRenderer?
    var env: [String: String] = [:]
    var lastPlayed: Date?
}

/// How an allotted storage drive is backed on macOS.
enum BottleDriveKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case sparsebundle, folder
    var id: String { rawValue }
    var name: String {
        switch self {
        case .sparsebundle: "APFS Drive"
        case .folder: "Folder Drive"
        }
    }
    var detail: String {
        switch self {
        case .sparsebundle: "Grows as used up to a hard macOS capacity cap (no sudo)"
        case .folder: "Instant folder mapped as a Windows drive letter"
        }
    }
}

/// A storage drive allotted to a Silvex bottle (`D:`–`Y:`).
struct BottleDrive: Codable, Identifiable, Equatable {
    var id = UUID()
    var letter: String
    var label: String
    var kind: BottleDriveKind
    var sizeGB: Int
    var path: String
    var createdAt = Date()

    var normalizedLetter: String { letter.uppercased() }
    var windowsRoot: String { "\(normalizedLetter):\\" }
}

/// Windows version reported to programs inside a bottle.
enum BottleWindowsVersion: String, Codable, CaseIterable, Hashable, Identifiable {
    case win11, win10, win81, win7
    var id: String { rawValue }
    var name: String {
        switch self {
        case .win11: "Windows 11"
        case .win10: "Windows 10"
        case .win81: "Windows 8.1"
        case .win7: "Windows 7"
        }
    }
    var currentVersion: String {
        switch self {
        case .win11, .win10: "6.3"
        case .win81: "6.3"
        case .win7: "6.1"
        }
    }
    var currentBuild: String {
        switch self {
        case .win11: "22631"
        case .win10: "19045"
        case .win81: "9600"
        case .win7: "7601"
        }
    }
    var major: Int { (self == .win11 || self == .win10) ? 10 : 6 }
    var minor: Int {
        switch self {
        case .win11, .win10: 0
        case .win81: 3
        case .win7: 1
        }
    }
    var productName: String {
        switch self {
        case .win11: "Windows 10 Pro"
        case .win10: "Windows 10 Pro"
        case .win81: "Windows 8.1 Pro"
        case .win7: "Windows 7 Ultimate"
        }
    }
}

/// Built-in tuning presets for Silvex bottles.
enum BottlePreset: String, CaseIterable, Identifiable {
    case defaults, balanced, maxFPS, legacy32, debugHUD
    var id: String { rawValue }
    var name: String {
        switch self {
        case .defaults: "Default"
        case .balanced: "Balanced"
        case .maxFPS: "Max FPS"
        case .legacy32: "Legacy 32-bit"
        case .debugHUD: "Debug HUD"
        }
    }
}

/// Built-in Windows utilities launchable inside a bottle.
enum BottleUtility: String, CaseIterable, Identifiable {
    case winecfg, regedit, taskmgr, cmd, control, explorer, uninstaller
    var id: String { rawValue }
    var name: String {
        switch self {
        case .winecfg: "winecfg"
        case .regedit: "regedit"
        case .taskmgr: "taskmgr"
        case .cmd: "cmd"
        case .control: "control"
        case .explorer: "explorer"
        case .uninstaller: "uninstaller"
        }
    }
    var arguments: [String] {
        switch self {
        case .winecfg: ["winecfg"]
        case .regedit: ["regedit"]
        case .taskmgr: ["taskmgr"]
        case .cmd: ["wineconsole", "cmd"]
        case .control: ["control"]
        case .explorer: ["explorer"]
        case .uninstaller: ["uninstaller"]
        }
    }
}

/// An isolated Windows environment (`WINEPREFIX`) pinned to an engine ID and renderer.
struct Bottle: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var engineID: String
    /// Set when switching engines so the player can roll back in one click.
    var previousEngineID: String?
    var renderer: BottleRenderer = .dxmt
    var sync: BottleSync = .msync
    var env: [String: String] = [:]
    var programs: [BottleProgram] = []
    var drives: [BottleDrive]?
    var int2eShim: Bool?
    var nvapiVersionShim: Bool?
    var d3d12Stub: Bool?
    var metalFX: Bool?
    var dxr: Bool?
    var metal4: Bool?
    var metalHUD: Bool?
    var maxFPS: Int?
    var gameMode: Bool?
    var advertiseAVX: Bool?
    var largeAddressAware: Bool?
    var windowsVersion: BottleWindowsVersion?
    var dpi: Int?
    var virtualDesktop: String?
    var dllOverrides: String?
    var ngxSigner: Bool?
    var hideWineExports: Bool?
    var createdAt = Date()
    var lastUsed: Date?

    mutating func applyPreset(_ preset: BottlePreset, availableRenderers: [BottleRenderer]) {
        switch preset {
        case .defaults:
            sync = .msync
            metalFX = false
            dxr = false
            metal4 = false
            metalHUD = false
            maxFPS = 0
            gameMode = false
            advertiseAVX = true
            largeAddressAware = true
            d3d12Stub = false
            int2eShim = false
            nvapiVersionShim = false
            virtualDesktop = ""
            windowsVersion = .win10
            ngxSigner = nil
            hideWineExports = nil
        case .balanced:
            if availableRenderers.contains(.d3dmetal) { renderer = .d3dmetal }
            sync = .msync
            metalFX = true
            dxr = false
            metal4 = false
            metalHUD = false
            maxFPS = 60
            gameMode = true
            advertiseAVX = true
            largeAddressAware = true
            d3d12Stub = false
            nvapiVersionShim = true
            windowsVersion = .win11
            ngxSigner = true
            hideWineExports = true
        case .maxFPS:
            if availableRenderers.contains(.d3dmetal) { renderer = .d3dmetal }
            sync = .msync
            metalFX = true
            dxr = false
            metal4 = true
            metalHUD = false
            maxFPS = 0
            gameMode = true
            advertiseAVX = true
            largeAddressAware = true
            d3d12Stub = false
            nvapiVersionShim = true
            windowsVersion = .win11
            ngxSigner = true
            hideWineExports = true
        case .legacy32:
            sync = .esync
            metalFX = false
            dxr = false
            metal4 = false
            metalHUD = false
            maxFPS = 60
            gameMode = false
            advertiseAVX = false
            largeAddressAware = true
            d3d12Stub = true
            nvapiVersionShim = false
            windowsVersion = .win7
            virtualDesktop = "1280x720"
        case .debugHUD:
            metalHUD = true
            gameMode = false
        }
    }
}

/// An installed engine on disk (either assembled from a manifest or Silvex's built-in engine).
struct InstalledBottleEngine: Identifiable, Equatable {
    let manifest: EngineManifest
    let root: URL
    let isBuiltInSilvex: Bool
    var id: String { manifest.id }
    var arch: String { manifest.arch }
    var displayName: String { manifest.displayName }

    var wineBinary: URL {
        if isBuiltInSilvex {
            let bin = root.appendingPathComponent("target/wine-cx/bin")
            let wine64 = bin.appendingPathComponent("wine64")
            return FileManager.default.isExecutableFile(atPath: wine64.path) ? wine64 : bin.appendingPathComponent("wine")
        }
        let bin = root.appendingPathComponent("engine/bin")
        let wine = bin.appendingPathComponent("wine")
        return FileManager.default.isExecutableFile(atPath: wine.path) ? wine : bin.appendingPathComponent("wine64")
    }

    var wineserverBinary: URL {
        if isBuiltInSilvex { return root.appendingPathComponent("target/wine-cx/bin/wineserver") }
        return root.appendingPathComponent("engine/bin/wineserver")
    }

    var hasD3DMetal: Bool {
        if isBuiltInSilvex {
            return FileManager.default.fileExists(atPath: root.appendingPathComponent("target/wine-cx/lib/external/D3DMetal.framework").path)
        }
        return rendererDir("d3dmetal").map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("external").path) } ?? false
    }

    func rendererDir(_ name: String) -> URL? {
        guard !isBuiltInSilvex else { return nil }
        let dir = root.appendingPathComponent("renderers/\(name)", isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return dir
    }

    func hasAccepted(_ license: String) -> Bool {
        (manifest.acceptedLicenses ?? []).contains(license)
    }

    var availableRenderers: [BottleRenderer] {
        BottleRenderer.allCases.filter { $0.availability(in: self) != .notShipped }
    }
}

/// Persistent catalog of bottles, kept separate from Silvex's main `Library.json`.
struct BottleLibrary: Codable, Equatable {
    var format = 1
    var bottles: [Bottle] = []
    var selectedID: UUID?

    var selected: Bottle? {
        bottles.first { $0.id == selectedID } ?? bottles.first
    }

    static var defaultRoot: URL { Library.directory.appendingPathComponent("Bottles", isDirectory: true) }

    static func load(from root: URL = defaultRoot) throws -> BottleLibrary {
        let file = root.appendingPathComponent("Library.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return BottleLibrary() }
        let data = try Data(contentsOf: file)
        return try JSONDecoder().decode(BottleLibrary.self, from: data)
    }

    func save(to root: URL = defaultRoot) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        let file = root.appendingPathComponent("Library.json")
        try data.write(to: file, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
