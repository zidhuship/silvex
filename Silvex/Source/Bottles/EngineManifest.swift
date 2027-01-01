// SPDX-License-Identifier: GPL-3.0-or-later
// Follows Highball's engine-manifest-v0 contract (https://github.com/gauthierpiarrette/highball, GPL-3.0).
import Foundation

/// An identified, architecture-specific Wine runtime assembled from checksum-pinned components.
/// Decoding stays permissive so older installed manifests remain readable; `validate()` enforces
/// the full v0 installation contract before any disk or network side effects.
struct EngineManifest: Codable, Sendable, Identifiable, Equatable {
    struct Extract: Codable, Sendable, Equatable {
        /// Path inside the archive to select (takes precedence over `strip`).
        var subpath: String?
        /// Single top-level directory to strip when extracting.
        var strip: String?
        /// Destination relative to the engine root (`engine`, `frameworks`, `renderers/dxmt/wine`).
        var into: String
    }

    struct Component: Codable, Sendable, Equatable {
        var kind: String
        var url: URL
        var sha256: String
        var size: Int?
        var license: String?
        var optional: Bool?
        /// License identifier that must be explicitly accepted before this component is installed.
        var acceptance: String?
        var extract: Extract?
        var note: String?
        var version: String?
        /// Install order among components of the same optionality (default 0, lower first).
        var order: Int?
        /// True when adding this component requires `wineboot -u` to refresh a prefix.
        var refreshesPrefix: Bool?

        var isOptional: Bool { optional ?? false }
    }

    var id: String
    var displayName: String
    var arch: String
    var minMacOS: String
    var requires: [String]?
    var notes: [String]?
    var channel: String?
    var baseEnv: [String: String]?
    var defaultRenderer: String?
    var direct3D9: String?
    /// Recorded locally by the installer; a manifest's own array never grants consent.
    var acceptedLicenses: [String]?
    var components: [String: Component]

    var isNativeARM64: Bool { arch == "arm64" }
    var requiresRosetta: Bool { (requires ?? []).contains("rosetta2") }
    var direct3D9UsesWined3d: Bool { direct3D9 == "wined3d" }
    var unixLibDir: String { Self.unixLibDir(arch: arch) }
    var pe64LibDir: String { Self.pe64LibDir(arch: arch) }
    var pe32LibDir: String { "i386-windows" }

    static func unixLibDir(arch: String) -> String { arch == "arm64" ? "aarch64-unix" : "x86_64-unix" }
    static func pe64LibDir(arch: String) -> String { arch == "arm64" ? "aarch64-windows" : "x86_64-windows" }

    static var currentMacOS: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    /// Numeric comparison of dotted versions (e.g. "26.4" vs "15.10.2").
    func runs(onMacOS version: String) -> Bool {
        let parse: (String) -> [Int] = { $0.split(separator: ".").map { Int($0) ?? 0 } }
        let floor = parse(minMacOS), have = parse(version)
        for i in 0..<max(floor.count, have.count) {
            let f = i < floor.count ? floor[i] : 0
            let h = i < have.count ? have[i] : 0
            if h != f { return h > f }
        }
        return true
    }

    /// Required components first, then optional, ascending `order` (default 0), then name.
    var orderedComponents: [(name: String, component: Component)] {
        components.sorted { a, b in
            if a.value.isOptional != b.value.isOptional { return !a.value.isOptional }
            if (a.value.order ?? 0) != (b.value.order ?? 0) { return (a.value.order ?? 0) < (b.value.order ?? 0) }
            return a.key < b.key
        }.map { ($0.key, $0.value) }
    }

    /// Unique license acceptance IDs requested by optional components in deterministic order.
    var requiredAcceptances: [String] {
        var seen = Set<String>()
        return orderedComponents.compactMap { $0.component.acceptance }.filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// Enforces the v0 installation contract before any download or disk mutation.
    func validate() throws {
        guard Self.isManifestName(id) else {
            throw Problem("The engine ID must start with a letter or number and contain only letters, numbers, periods, underscores or hyphens.")
        }
        guard !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Problem("The engine displayName must not be blank.")
        }
        guard arch == "x86_64" || arch == "arm64" else {
            throw Problem("This engine architecture is not supported. Use x86_64 or arm64.")
        }
        guard minMacOS.range(of: #"\A[0-9]+(?:\.[0-9]+){0,2}\z"#, options: .regularExpression) != nil,
              minMacOS.split(separator: ".").allSatisfy({ Int($0) != nil }) else {
            throw Problem("The engine minMacOS must be a numeric version, such as 14, 14.0 or 14.0.1.")
        }
        guard let wine = components["wine"] else {
            throw Problem("This manifest does not describe a complete engine. It must include a Wine component.")
        }
        guard wine.kind == "engine", !wine.isOptional, wine.extract?.into == "engine" else {
            throw Problem("The Wine component must have kind 'engine', be required, and extract into 'engine'.")
        }
        let kinds: Set<String> = ["engine", "frameworks", "runtime", "renderer", "patch", "tool"]
        for name in components.keys.sorted() {
            let component = components[name]!
            guard Self.isManifestName(name) else {
                throw Problem("The manifest contains an invalid component name.")
            }
            guard kinds.contains(component.kind) else {
                throw Problem("Component '\(name)' has an unsupported kind '\(component.kind)'.")
            }
            guard Self.isComponentURL(component.url) else {
                throw Problem("Component '\(name)' must use an HTTP or HTTPS URL with a host, or an absolute local file URL.")
            }
            guard component.sha256.range(of: #"\A[0-9A-Fa-f]{64}\z"#, options: .regularExpression) != nil else {
                throw Problem("Component '\(name)' must have a 64-character hexadecimal SHA-256 checksum.")
            }
            guard component.size.map({ $0 >= 0 }) ?? true else {
                throw Problem("Component '\(name)' size must not be negative.")
            }
            if let extract = component.extract {
                let paths = [extract.into, extract.subpath, extract.strip].compactMap { $0 }
                guard paths.allSatisfy(Self.isManifestPath) else {
                    throw Problem("Component extraction paths must be relative and stay inside the engine folder.")
                }
            }
        }
    }

    static func isManifestName(_ name: String) -> Bool {
        name.range(of: #"\A[A-Za-z0-9][A-Za-z0-9._-]*\z"#, options: .regularExpression) != nil
    }

    static func isManifestPath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\\")
            && !path.utf8.contains(0) && !path.split(separator: "/").contains("..")
    }

    static func isComponentURL(_ url: URL) -> Bool {
        if url.isFileURL {
            return url.path.hasPrefix("/") && [nil, "", "localhost"].contains(url.host?.lowercased())
        }
        return ["http", "https"].contains(url.scheme?.lowercased() ?? "") && !(url.host ?? "").isEmpty
    }

    // MARK: Engine revision & prefix refresh rules

    /// Splits a conventional `<line>-r<N>` identifier into `(line, revision)`.
    static func revision(of id: String) -> (line: String, rev: Int)? {
        guard let range = id.range(of: #"-r(\d+)\z"#, options: .regularExpression) else { return nil }
        let line = String(id[..<range.lowerBound])
        let rev = Int(id[range].dropFirst(2))
        return rev.map { (line, $0) }
    }

    /// True when two engine IDs share a line and `current` is at or newer than `wanted`.
    static func isAtOrAfter(current: String, wanted: String) -> Bool {
        if current == wanted { return true }
        guard let a = revision(of: current), let b = revision(of: wanted), a.line == b.line else { return false }
        return a.rev >= b.rev
    }

    /// True when switching a bottle between two manifests needs `wineboot -u` to refresh the prefix.
    static func needsPrefixRefresh(from old: EngineManifest?, to new: EngineManifest) -> Bool {
        guard let old else { return true }
        if old.id == new.id { return false }
        if old.arch != new.arch { return true }
        if old.components["wine"]?.sha256.lowercased() != new.components["wine"]?.sha256.lowercased() { return true }
        let added = Set(new.components.keys).subtracting(old.components.keys)
        if added.contains(where: { new.components[$0]?.refreshesPrefix == true }) { return true }
        return !isAtOrAfter(current: old.id, wanted: new.id)
    }
}
