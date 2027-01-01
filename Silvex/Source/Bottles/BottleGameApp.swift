// SPDX-License-Identifier: GPL-3.0-or-later
// Native macOS Game Mode `.app` wrapper builder and standalone shortcut exporter for Silvex Bottles.
import Foundation

enum BottleGameApp {
    static let bundleIdentifier = "io.github.zidhuship.silvex.game"

    static func gameAppsDir(root: URL = BottleLibrary.defaultRoot) -> URL {
        root.appendingPathComponent("GameApps", isDirectory: true)
    }

    static func sanitizeName(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = raw.unicodeScalars.map { forbidden.contains($0) ? "-" : String($0) }.joined()
        let trimmed = cleaned.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return trimmed.isEmpty ? "Silvex Game" : String(trimmed.prefix(64))
    }

    static func xmlEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func plistContents(name: String, identifier: String = bundleIdentifier, executable: String = "wine", iconFile: String? = nil, uiElement: Bool = true) -> String {
        let iconLine = iconFile.map { "<key>CFBundleIconFile</key><string>\(xmlEscape($0))</string>\n" } ?? ""
        let uiLine = uiElement ? "<key>LSUIElement</key><true/>\n" : ""
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleExecutable</key><string>\(xmlEscape(executable))</string>
        <key>CFBundleIdentifier</key><string>\(xmlEscape(identifier))</string>
        <key>CFBundleName</key><string>\(xmlEscape(name))</string>
        <key>CFBundleDisplayName</key><string>\(xmlEscape(name))</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
        <key>LSSupportsGameMode</key><true/>
        \(uiLine)<key>NSHighResolutionCapable</key><true/>
        <key>NSPrincipalClass</key><string>WineApplication</string>
        \(iconLine)</dict></plist>
        """
    }

    /// Creates or refreshes a `LSSupportsGameMode` `.app` wrapper around `wineBinary` (x86_64 Wine)
    /// using hard links into `lib/wine/x86_64-unix` so `ntdll.so` resolves relative paths identically.
    /// Returns the loader path to exec, or `wineBinary` untouched if not applicable (e.g. ARM64 wine.app).
    static func ensureGameModeLoader(
        for wineBinary: URL,
        name: String,
        icon: URL? = nil,
        root: URL = BottleLibrary.defaultRoot
    ) -> URL {
        let fm = FileManager.default
        let prefix = wineBinary.deletingLastPathComponent().deletingLastPathComponent().resolvingSymlinksInPath()
        let unixDir = prefix.appendingPathComponent("lib/wine/x86_64-unix", isDirectory: true)
        let ntdll = unixDir.appendingPathComponent("ntdll.so")
        guard fm.fileExists(atPath: ntdll.path),
              !fm.fileExists(atPath: prefix.appendingPathComponent("lib/wine/aarch64-unix/wine.app").path) else {
            return wineBinary
        }

        let safeName = sanitizeName(name)
        let appURL = gameAppsDir(root: root).appendingPathComponent("\(safeName).app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        do {
            try fm.createDirectory(at: macos, withIntermediateDirectories: true)
            try fm.createDirectory(at: resources, withIntermediateDirectories: true)

            // Mirror Unix loader + .so files via hard link (copy fallback across volumes).
            let unixFiles = try fm.contentsOfDirectory(at: unixDir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            for src in unixFiles {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: src.path, isDirectory: &isDir), !isDir.boolValue else { continue }
                let dst = macos.appendingPathComponent(src.lastPathComponent)
                try mirrorFile(src, to: dst, fm: fm)
            }

            // Link sibling lib/wine architecture folders (x86_64-windows, i386-windows, x86_64-unix, etc.).
            let wineLib = prefix.appendingPathComponent("lib/wine", isDirectory: true)
            for item in (try? fm.contentsOfDirectory(at: wineLib, includingPropertiesForKeys: nil)) ?? [] {
                ensureSymlink(to: item.path, at: macos.appendingPathComponent(item.lastPathComponent), fm: fm)
            }

            // Link top-level bin/, share/, and lib/* so ../../bin, ../../share, and @loader_path/../.. resolve.
            let libDir = prefix.appendingPathComponent("lib", isDirectory: true)
            for item in (try? fm.contentsOfDirectory(at: libDir, includingPropertiesForKeys: nil)) ?? [] {
                ensureSymlink(to: item.path, at: appURL.appendingPathComponent(item.lastPathComponent), fm: fm)
            }
            for sub in ["bin", "share"] {
                let target = prefix.appendingPathComponent(sub)
                if fm.fileExists(atPath: target.path) {
                    ensureSymlink(to: target.path, at: appURL.appendingPathComponent(sub), fm: fm)
                }
            }

            var iconFile: String?
            if let icon, fm.fileExists(atPath: icon.path), icon.pathExtension.lowercased() == "icns" {
                let iconDst = resources.appendingPathComponent("game.icns")
                if fm.fileExists(atPath: iconDst.path) { try? fm.removeItem(at: iconDst) }
                try? fm.copyItem(at: icon, to: iconDst)
                iconFile = "game"
            }

            let plistURL = contents.appendingPathComponent("Info.plist")
            let plistData = Data(plistContents(name: safeName, iconFile: iconFile).utf8)
            if (try? Data(contentsOf: plistURL)) != plistData {
                try plistData.write(to: plistURL, options: .atomic)
            }

            let loader = macos.appendingPathComponent("wine")
            return fm.isExecutableFile(atPath: loader.path) ? loader : wineBinary
        } catch {
            return wineBinary
        }
    }

    /// Exports a double-clickable standalone macOS `.app` launcher for a Bottle program.
    static func exportShortcutApp(
        program: BottleProgram,
        bottle: Bottle,
        engine: InstalledBottleEngine,
        destinationDir: URL,
        inputSettings: InputSettings = InputSettings(),
        root: URL = BottleLibrary.defaultRoot
    ) throws -> URL {
        let fm = FileManager.default
        let safeName = sanitizeName(program.name)
        let appURL = destinationDir.appendingPathComponent("\(safeName).app", isDirectory: true)
        let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
        let macos = contents.appendingPathComponent("MacOS", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        if fm.fileExists(atPath: appURL.path) { try fm.removeItem(at: appURL) }
        try fm.createDirectory(at: macos, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)

        let spec = try BottleRunner.launchSpec(
            bottle: bottle,
            engine: engine,
            arguments: [program.path] + program.arguments,
            rendererOverride: program.renderer,
            programEnv: program.env,
            workingDirectory: URL(fileURLWithPath: program.path).deletingLastPathComponent(),
            inputSettings: inputSettings,
            mountDrives: false,
            root: root
        )

        func shQuote(_ s: String) -> String {
            "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        var lines = [
            "#!/bin/sh",
            "# Generated by Silvex for bottle \(bottle.name)",
            "set -e"
        ]
        for key in spec.environment.keys.sorted() {
            guard key != "HOME", key != "USER", key != "LOGNAME", key != "TMPDIR", key != "LANG", key != "__CF_USER_TEXT_ENCODING" else { continue }
            if let val = spec.environment[key] {
                lines.append("export \(key)=\(shQuote(val))")
            }
        }
        lines.append("cd \(shQuote(spec.workingDirectory.path))")
        let cmd = ([spec.executable.path] + spec.arguments).map(shQuote).joined(separator: " ")
        lines.append("exec \(cmd)")
        let scriptURL = macos.appendingPathComponent("launch")
        try (lines.joined(separator: "\n") + "\n").write(to: scriptURL, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        var iconFile: String?
        if let appIcon = Bundle.main.url(forResource: "Silvex", withExtension: "icns"),
           fm.fileExists(atPath: appIcon.path) {
            try? fm.copyItem(at: appIcon, to: resources.appendingPathComponent("game.icns"))
            iconFile = "game"
        }

        let id = "\(bundleIdentifier).\(safeName.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" })"
        let plist = plistContents(name: safeName, identifier: id, executable: "launch", iconFile: iconFile, uiElement: false)
        try plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        return appURL
    }

    private static func mirrorFile(_ src: URL, to dst: URL, fm: FileManager) throws {
        if let sAttr = try? fm.attributesOfItem(atPath: src.path),
           let dAttr = try? fm.attributesOfItem(atPath: dst.path),
           let sInode = sAttr[.systemFileNumber] as? NSNumber,
           let dInode = dAttr[.systemFileNumber] as? NSNumber,
           sInode == dInode {
            return
        }
        if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
        do {
            try fm.linkItem(at: src, to: dst)
        } catch {
            try fm.copyItem(at: src, to: dst)
        }
    }

    private static func ensureSymlink(to target: String, at link: URL, fm: FileManager) {
        if let existing = try? fm.destinationOfSymbolicLink(atPath: link.path), existing == target {
            return
        }
        try? fm.removeItem(at: link)
        try? fm.createSymbolicLink(atPath: link.path, withDestinationPath: target)
    }
}
