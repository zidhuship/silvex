// SPDX-License-Identifier: GPL-3.0-or-later
// Non-destructive runtime, WoW64, Metal, shim, storage, and controller diagnostics for Silvex Bottles.
import Foundation

struct BottleDiagnosticItem: Equatable {
    enum Status: String { case ok = "OK", warn = "WARN", missing = "MISSING" }
    let status: Status
    let label: String
    let detail: String
}

struct BottleDiagnosticReport {
    let items: [BottleDiagnosticItem]
    let controllersJSON: String?

    var summary: String {
        let ok = items.filter { $0.status == .ok }.count
        let warn = items.filter { $0.status == .warn }.count
        let missing = items.filter { $0.status == .missing }.count
        return "\(ok) OK · \(warn) warnings · \(missing) missing"
    }

    var formattedText: String {
        var lines = ["Silvex Engine Diagnostics (\(summary))", ""]
        for item in items {
            lines.append("[\(item.status.rawValue)] \(item.label): \(item.detail)")
        }
        if let controllersJSON, !controllersJSON.isEmpty {
            lines.append("")
            lines.append("Controllers:")
            lines.append(controllersJSON)
        }
        return lines.joined(separator: "\n")
    }
}

enum BottleDiagnostics {
    static func run(
        bottle: Bottle?,
        engine: InstalledBottleEngine?,
        root: URL = BottleLibrary.defaultRoot
    ) -> BottleDiagnosticReport {
        let fm = FileManager.default
        var items = [BottleDiagnosticItem]()

        // Host hardware & macOS
        let osVer = EngineManifest.currentMacOS
        let ramGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824.0
        let cpuCount = ProcessInfo.processInfo.processorCount
        items.append(.init(status: .ok, label: "Host", detail: String(format: "macOS %@ · %d cores · %.0f GB RAM", osVer, cpuCount, ramGB)))

        let freeBytes = BottleStorage.hostFreeBytes(at: root)
        items.append(.init(
            status: freeBytes >= 5 * 1_073_741_824 ? .ok : .warn,
            label: "Disk free",
            detail: BottleStorage.formatBytes(freeBytes)
        ))

        let rosettaOK = fm.fileExists(atPath: "/Library/Apple/usr/libexec/oah/libRosettaRuntime")
            || fm.fileExists(atPath: "/usr/libexec/rosetta/runtime")
        items.append(.init(status: rosettaOK ? .ok : .warn, label: "Rosetta 2", detail: rosettaOK ? "Installed" : "Not detected (x86_64 engines need Rosetta 2)"))

        var padJSON: String?
        if let engine {
            let wineDir = engine.isBuiltInSilvex ? engine.root.appendingPathComponent("target/wine-cx") : engine.root.appendingPathComponent("engine")
            let libWine = wineDir.appendingPathComponent("lib/wine")
            let win64 = libWine.appendingPathComponent("x86_64-windows")
            let win32 = libWine.appendingPathComponent("i386-windows")
            let unix64 = libWine.appendingPathComponent("x86_64-unix")

            let countDLLs: (URL) -> Int = { dir in
                ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.lowercased().hasSuffix(".dll") }.count
            }
            let n64 = countDLLs(win64)
            let n32 = countDLLs(win32)
            let hasWow64 = fm.fileExists(atPath: win64.appendingPathComponent("wow64.dll").path)
            items.append(.init(
                status: (n64 > 0 && n32 > 0 && hasWow64) ? .ok : .warn,
                label: "WoW64",
                detail: n32 > 0 && hasWow64 ? "x86_64 (\(n64) DLLs) + i386 (\(n32) DLLs) + wow64.dll" : "64-bit only (\(n64) DLLs)"
            ))

            let hasD3DMetal = engine.hasD3DMetal
            items.append(.init(status: hasD3DMetal ? .ok : .missing, label: "D3DMetal", detail: hasD3DMetal ? "Available" : "Not present in engine"))

            let ext = wineDir.appendingPathComponent("lib/external")
            let hasCrossArch = fm.fileExists(atPath: ext.appendingPathComponent("CrossArchitecture.framework").path)
            if engine.isBuiltInSilvex {
                items.append(.init(status: hasCrossArch ? .ok : .warn, label: "CrossArchitecture", detail: hasCrossArch ? "Present" : "Missing"))
            }

            let hasSDL = fm.fileExists(atPath: wineDir.appendingPathComponent("lib/libSDL2-2.0.0.dylib").path)
            let hasWineBus = fm.fileExists(atPath: unix64.appendingPathComponent("winebus.so").path)
            items.append(.init(status: hasSDL && hasWineBus ? .ok : .warn, label: "WineBus / SDL2", detail: hasSDL && hasWineBus ? "libSDL2 + winebus.so ready" : "Incomplete"))

            let hasOpenCL = fm.fileExists(atPath: unix64.appendingPathComponent("opencl.so").path)
            items.append(.init(status: hasOpenCL ? .ok : .warn, label: "OpenCL", detail: hasOpenCL ? "x86_64 opencl.so ready" : "Missing"))

            let stampURL = wineDir.appendingPathComponent(".silvex-patches")
            if let stamp = try? String(contentsOf: stampURL, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), !stamp.isEmpty {
                items.append(.init(status: .ok, label: "Patch stamp", detail: String(stamp.prefix(16))))
            }

            let shimsRoot = engine.root.appendingPathComponent("target/shims")
            let shimChecks: [(String, String)] = [
                ("int2e-shim/version.dll", "int2e"),
                ("d3d12-stub/d3d12.dll", "d3d12-stub"),
                ("nvapi-shim/nvapi64.dll", "nvapi-shim")
            ]
            let foundShims = shimChecks.filter { fm.fileExists(atPath: shimsRoot.appendingPathComponent($0.0).path) }.map(\.1)
            items.append(.init(
                status: foundShims.count == shimChecks.count ? .ok : (foundShims.isEmpty ? .missing : .warn),
                label: "Runtime shims",
                detail: foundShims.isEmpty ? "None installed" : foundShims.joined(separator: ", ")
            ))

            let bridge = engine.root.appendingPathComponent("target/svx-pad-bridge")
            if fm.isExecutableFile(atPath: bridge.path) {
                items.append(.init(status: .ok, label: "Pad bridge", detail: "svx-pad-bridge ready"))
                padJSON = runCapture(executable: bridge, arguments: [])
            } else {
                items.append(.init(status: .missing, label: "Pad bridge", detail: "svx-pad-bridge not bundled"))
            }
        } else {
            items.append(.init(status: .missing, label: "Engine", detail: "No engine selected"))
        }

        if let bottle {
            let prefix = BottleRunner.prefixURL(for: bottle, root: root)
            let hasSysReg = fm.fileExists(atPath: prefix.appendingPathComponent("system.reg").path)
            let hasUserReg = fm.fileExists(atPath: prefix.appendingPathComponent("user.reg").path)
            let hasBusStamp = fm.fileExists(atPath: prefix.appendingPathComponent(".silvex-winebus-v1").path)
            let hasCompatStamp = fm.fileExists(atPath: prefix.appendingPathComponent(".silvex-compat-v1").path)
            items.append(.init(
                status: hasSysReg && hasUserReg ? .ok : .warn,
                label: "Bottle prefix",
                detail: hasSysReg && hasUserReg
                    ? "Initialized · WineBus=\(hasBusStamp ? "yes" : "pending") · Compat=\(hasCompatStamp ? "yes" : "pending")"
                    : "Not yet initialized (run Refresh Prefix)"
            ))

            let drives = bottle.drives ?? []
            if !drives.isEmpty {
                let mountedCount = drives.filter { BottleStorage.isMounted(drive: $0, bottleID: bottle.id, root: root) }.count
                items.append(.init(
                    status: mountedCount == drives.count ? .ok : .warn,
                    label: "Storage drives",
                    detail: "\(mountedCount)/\(drives.count) ready"
                ))
            }

            let sys32 = prefix.appendingPathComponent("drive_c/windows/system32")
            let activeShims = [
                ("version.dll", "silvex-int2e: ", "int2e"),
                ("d3d12.dll", "silvex-d3d12-stub", "d3d12-stub"),
                ("nvapi64.dll", "SVX_NVAPI_DRIVER", "nvapi-shim")
            ].filter { name, marker, _ in
                (try? Data(contentsOf: sys32.appendingPathComponent(name)))?.range(of: Data(marker.utf8)) != nil
            }.map(\.2)
            items.append(.init(
                status: .ok,
                label: "Staged shims",
                detail: activeShims.isEmpty ? "None active" : activeShims.joined(separator: ", ")
            ))
        }

        return BottleDiagnosticReport(items: items, controllersJSON: padJSON)
    }

    private static func runCapture(executable: URL, arguments: [String]) -> String? {
        let p = Process()
        let out = Pipe()
        p.executableURL = executable
        p.arguments = arguments
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
