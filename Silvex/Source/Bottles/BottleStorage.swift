// SPDX-License-Identifier: GPL-3.0-or-later
// Virtual drive & storage allotment system for Silvex Wine environments (Bottles).
// Supports instant folder drives and hard-capped APFS sparsebundle disk images (no sudo).
import Darwin
import Foundation

enum BottleStorage {
    static let allowedLetters: [String] = (68...89).compactMap { UnicodeScalar($0).map { String($0) } } // D..Y
    static let minSizeGB = 1
    static let maxSizeGB = 4096
    static let reserveBytes: Int64 = 2 * 1024 * 1024 * 1024 // Keep 2 GiB headroom for macOS

    static func storageRoot(root: URL = BottleLibrary.defaultRoot) -> URL {
        root.appendingPathComponent("Storage", isDirectory: true)
    }

    static func bottleStorageDir(for bottleID: UUID, root: URL = BottleLibrary.defaultRoot) -> URL {
        storageRoot(root: root).appendingPathComponent(bottleID.uuidString, isDirectory: true)
    }

    static func mountPoint(for bottleID: UUID, letter: String, root: URL = BottleLibrary.defaultRoot) -> URL {
        storageRoot(root: root)
            .appendingPathComponent("Mounts", isDirectory: true)
            .appendingPathComponent("\(bottleID.uuidString)-\(letter.uppercased())", isDirectory: true)
    }

    static func defaultPath(
        for bottleID: UUID,
        letter: String,
        kind: BottleDriveKind,
        customParent: URL? = nil,
        root: URL = BottleLibrary.defaultRoot
    ) -> URL {
        let upper = letter.uppercased()
        let base = customParent ?? bottleStorageDir(for: bottleID, root: root)
        return kind == .sparsebundle
            ? base.appendingPathComponent("\(upper).sparsebundle", isDirectory: true)
            : base.appendingPathComponent(upper, isDirectory: true)
    }

    static func hostFreeBytes(at url: URL = URL(fileURLWithPath: NSHomeDirectory())) -> Int64 {
        let probe = existingAncestor(of: url)
        let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        if let avail = values?.volumeAvailableCapacity { return Int64(avail) }
        return 0
    }

    static func existingAncestor(of url: URL) -> URL {
        var cur = url
        let fm = FileManager.default
        while !fm.fileExists(atPath: cur.path) && cur.path != "/" {
            cur = cur.deletingLastPathComponent()
        }
        return cur
    }

    static func formatBytes(_ bytes: Int64) -> String {
        let gb = Double(max(0, bytes)) / 1_073_741_824.0
        if gb >= 1.0 { return String(format: "%.1f GB", gb) }
        let mb = Double(max(0, bytes)) / 1_048_576.0
        if mb >= 1.0 { return String(format: "%.0f MB", mb) }
        return "\(max(0, bytes) / 1024) KB"
    }

    static func directorySize(of url: URL) -> Int64 {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return 0 }
        guard let en = fm.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey], options: [.skipsHiddenFiles]) else {
            return 0
        }
        var total: Int64 = 0
        for case let item as URL in en {
            guard let vals = try? item.resourceValues(forKeys: [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]),
                  vals.isRegularFile == true else { continue }
            total += Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
        }
        return total
    }

    static func usedLetters(in prefix: URL, existing: [BottleDrive] = []) -> Set<String> {
        var used = Set<String>(["A", "B", "C", "Z"])
        for drive in existing { used.insert(drive.normalizedLetter) }
        let dd = prefix.appendingPathComponent("dosdevices", isDirectory: true)
        if let entries = try? FileManager.default.contentsOfDirectory(atPath: dd.path) {
            for name in entries where name.count == 2 && name.hasSuffix(":") {
                used.insert(String(name.prefix(1)).uppercased())
            }
        }
        return used
    }

    static func validate(
        letter: String,
        label: String,
        kind: BottleDriveKind,
        sizeGB: Int,
        usedLetters: Set<String>,
        hostFreeBytes: Int64
    ) throws -> String {
        let upper = letter.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard upper.count == 1, allowedLetters.contains(upper) else {
            throw Problem("Choose a drive letter between D and Y. C and Z are reserved.")
        }
        guard !usedLetters.contains(upper) else {
            throw Problem("Drive \(upper): is already in use in this bottle.")
        }
        guard sizeGB >= minSizeGB && sizeGB <= maxSizeGB else {
            throw Problem("Choose a storage size between \(minSizeGB) GB and \(maxSizeGB) GB.")
        }
        let requested = Int64(sizeGB) * 1_073_741_824
        if kind == .sparsebundle && hostFreeBytes > 0 && requested > max(0, hostFreeBytes - reserveBytes) {
            let maxSafeGB = max(0, Int((hostFreeBytes - reserveBytes) / 1_073_741_824))
            throw Problem("Only \(formatBytes(hostFreeBytes)) is free on this disk. Choose \(maxSafeGB) GB or less, or pick an external drive.")
        }
        return upper
    }

    static func isMounted(mount: URL) -> Bool {
        var mStat = stat(), pStat = stat()
        guard lstat(mount.path, &mStat) == 0,
              lstat(mount.deletingLastPathComponent().path, &pStat) == 0 else { return false }
        return mStat.st_dev != pStat.st_dev
    }

    static func isMounted(drive: BottleDrive, bottleID: UUID, root: URL = BottleLibrary.defaultRoot) -> Bool {
        switch drive.kind {
        case .folder:
            return FileManager.default.fileExists(atPath: drive.path)
        case .sparsebundle:
            return isMounted(mount: mountPoint(for: bottleID, letter: drive.normalizedLetter, root: root))
        }
    }

    static func activeHostURL(for drive: BottleDrive, bottleID: UUID, root: URL = BottleLibrary.defaultRoot) -> URL {
        drive.kind == .sparsebundle
            ? mountPoint(for: bottleID, letter: drive.normalizedLetter, root: root)
            : URL(fileURLWithPath: drive.path, isDirectory: true)
    }

    static func linkDosDevice(letter: String, target: URL, in prefix: URL) throws {
        let fm = FileManager.default
        let dd = prefix.appendingPathComponent("dosdevices", isDirectory: true)
        try fm.createDirectory(at: dd, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let link = dd.appendingPathComponent("\(letter.lowercased()):")
        if fm.fileExists(atPath: link.path) || (try? fm.attributesOfItem(atPath: link.path)) != nil {
            if let existing = try? fm.destinationOfSymbolicLink(atPath: link.path), existing == target.path { return }
            try fm.removeItem(at: link)
        }
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: target.path)
    }

    static func unlinkDosDevice(letter: String, in prefix: URL) {
        let link = prefix.appendingPathComponent("dosdevices/\(letter.lowercased()):")
        if (try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil {
            try? FileManager.default.removeItem(at: link)
        }
    }

    static func provision(
        bottle: Bottle,
        letter: String,
        label: String,
        kind: BottleDriveKind,
        sizeGB: Int,
        customParent: URL? = nil,
        root: URL = BottleLibrary.defaultRoot
    ) throws -> BottleDrive {
        let prefix = BottleRunner.prefixURL(for: bottle, root: root)
        let targetParent = customParent ?? bottleStorageDir(for: bottle.id, root: root)
        let free = hostFreeBytes(at: targetParent)
        let upper = try validate(
            letter: letter,
            label: label,
            kind: kind,
            sizeGB: sizeGB,
            usedLetters: usedLetters(in: prefix, existing: bottle.drives ?? []),
            hostFreeBytes: free
        )
        let fm = FileManager.default
        try fm.createDirectory(at: targetParent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let trimmedLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLabel = trimmedLabel.isEmpty ? "Games" : trimmedLabel
        let drivePath = defaultPath(for: bottle.id, letter: upper, kind: kind, customParent: customParent, root: root)
        let drive = BottleDrive(letter: upper, label: cleanLabel, kind: kind, sizeGB: sizeGB, path: drivePath.path)

        switch kind {
        case .folder:
            try fm.createDirectory(at: drivePath, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try linkDosDevice(letter: upper, target: drivePath, in: prefix)
        case .sparsebundle:
            guard !fm.fileExists(atPath: drivePath.path) else {
                throw Problem("A storage image already exists at \(drivePath.path).")
            }
            let volName = sanitizedVolumeName("Silvex \(upper) \(cleanLabel)")
            try runHDIUtil([
                "create", "-type", "SPARSEBUNDLE", "-size", "\(sizeGB)g",
                "-fs", "APFS", "-volname", volName, drivePath.path
            ])
            do {
                try mount(drive: drive, bottleID: bottle.id, in: prefix, root: root)
            } catch {
                try? fm.removeItem(at: drivePath)
                throw error
            }
        }
        return drive
    }

    static func mount(drive: BottleDrive, bottleID: UUID, in prefix: URL, root: URL = BottleLibrary.defaultRoot) throws {
        let fm = FileManager.default
        let target = activeHostURL(for: drive, bottleID: bottleID, root: root)
        switch drive.kind {
        case .folder:
            guard fm.fileExists(atPath: drive.path) else {
                throw Problem("Folder for drive \(drive.normalizedLetter): is missing at \(drive.path).")
            }
            try linkDosDevice(letter: drive.normalizedLetter, target: target, in: prefix)
        case .sparsebundle:
            guard fm.fileExists(atPath: drive.path) else {
                throw Problem("Disk image for drive \(drive.normalizedLetter): is missing at \(drive.path).")
            }
            if !isMounted(mount: target) {
                try fm.createDirectory(at: target, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                try runHDIUtil(["attach", "-nobrowse", "-owners", "on", "-mountpoint", target.path, drive.path])
            }
            try linkDosDevice(letter: drive.normalizedLetter, target: target, in: prefix)
        }
    }

    static func unmount(drive: BottleDrive, bottleID: UUID, root: URL = BottleLibrary.defaultRoot) throws {
        guard drive.kind == .sparsebundle else { return }
        let mp = mountPoint(for: bottleID, letter: drive.normalizedLetter, root: root)
        guard isMounted(mount: mp) else { return }
        try runHDIUtil(["detach", mp.path])
    }

    static func ensureMounted(drives: [BottleDrive], bottleID: UUID, in prefix: URL, root: URL = BottleLibrary.defaultRoot) throws {
        for drive in drives {
            try mount(drive: drive, bottleID: bottleID, in: prefix, root: root)
        }
    }

    static func remove(
        drive: BottleDrive,
        bottleID: UUID,
        in prefix: URL,
        deleteFiles: Bool,
        root: URL = BottleLibrary.defaultRoot
    ) throws {
        if drive.kind == .sparsebundle {
            try? unmount(drive: drive, bottleID: bottleID, root: root)
        }
        unlinkDosDevice(letter: drive.normalizedLetter, in: prefix)
        if deleteFiles {
            let ownedRoot = bottleStorageDir(for: bottleID, root: root).resolvingSymlinksInPath().standardizedFileURL
            let candidate = URL(fileURLWithPath: drive.path).resolvingSymlinksInPath().standardizedFileURL
            guard candidate.path.hasPrefix(ownedRoot.path + "/") else {
                return // Never delete user-chosen folders outside Silvex's Storage/<bottle-id>/ directory.
            }
            if FileManager.default.fileExists(atPath: candidate.path) {
                try FileManager.default.removeItem(at: candidate)
            }
        }
    }

    static func isOwned(drive: BottleDrive, bottleID: UUID, root: URL = BottleLibrary.defaultRoot) -> Bool {
        let ownedRoot = bottleStorageDir(for: bottleID, root: root).resolvingSymlinksInPath().standardizedFileURL
        let candidate = URL(fileURLWithPath: drive.path).resolvingSymlinksInPath().standardizedFileURL
        return candidate.path.hasPrefix(ownedRoot.path + "/")
    }

    private static func sanitizedVolumeName(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let cleaned = String(raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
            .trimmingCharacters(in: .whitespaces)
        return String((cleaned.isEmpty ? "Silvex Drive" : cleaned).prefix(32))
    }

    private static func runHDIUtil(_ args: [String]) throws {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = pipe
        try task.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else {
            let msg = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(task.terminationStatus)"
            throw Problem("Disk image command failed: \(msg)")
        }
    }
}
