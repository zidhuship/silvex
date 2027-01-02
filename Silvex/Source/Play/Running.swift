// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// Held while a game or setup runs, so that two copies of Silvex never work on the same saves and engine at once.
/// macOS lets go of it when Silvex ends, however it ends.
final class PlayLease: @unchecked Sendable {
    private let file: Int32
    init(directory: URL = Library.directory) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        file = open(directory.appendingPathComponent("play.lock").path,O_CREAT | O_EXLOCK | O_WRONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC,0o600)
        // A disk that knows no locks is no reason to keep anyone from playing.
        if file < 0, errno == EWOULDBLOCK { throw Problem("Another copy of Silvex is running a game or setup. Close it first.") }
    }
    deinit { if file >= 0 { close(file) } }
}

/// The game or setup Silvex started, and how to end all of it.
enum Running {
    private static let lock = NSLock()
    private static var root: pid_t = 0
    static func begin(_ pid: pid_t) { lock.withLock { root = pid } }
    static func end() { lock.withLock { root = 0 } }
    private static func current() -> pid_t { lock.withLock { root } }
    /// The first process of the game or setup that runs now, 0 without one.
    static func playing() -> pid_t { current() }

    static func parents() -> [pid_t:pid_t] {
        var list = [pid_t](repeating:0,count:Int(proc_listallpids(nil,0)) + 64)
        let count = proc_listallpids(&list,Int32(list.count * MemoryLayout<pid_t>.stride))
        var result = [pid_t:pid_t]()
        for pid in list.prefix(Int(max(0,count))) where pid > 1 {
            var info = proc_bsdshortinfo()
            let size = Int32(MemoryLayout<proc_bsdshortinfo>.stride)
            guard proc_pidinfo(pid,PROC_PIDT_SHORTBSDINFO,0,&info,size) == size, info.pbsi_uid == getuid() else { continue }
            result[pid] = pid_t(info.pbsi_ppid)
        }
        return result
    }
    /// A process and all that came from it, children before their parents.
    static func family(of root: pid_t, in parents: [pid_t:pid_t]) -> [pid_t] {
        guard root > 1 else { return [] }
        var found = [root], next = 0
        while next < found.count {
            let parent = found[next]
            found += parents.filter { $0.value == parent && !found.contains($0.key) }.map(\.key).sorted()
            next += 1
        }
        return found.reversed()
    }
    /// Where a process works. Wine runs its helpers from a temporary folder, so their own path says nothing about the engine.
    private static func workplace(_ pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid,PROC_PIDVNODEPATHINFO,0,&info,size) == size else { return nil }
        return withUnsafePointer(to:&info.pvi_cdir.vip_path) { $0.withMemoryRebound(to:CChar.self,capacity:Int(MAXPATHLEN)) { String(cString:$0) } }
    }
    static func started(_ pid: pid_t) -> Date? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size else { return nil }
        return Date(timeIntervalSince1970:Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec)/1e6)
    }
    /// Programs of the engine that left the family, such as Wine's server and helpers and the shader builders.
    static func strays(under folder: URL, in parents: [pid_t:pid_t]) -> [pid_t] {
        let prefix = folder.resolvingSymlinksInPath().path + "/"
        return parents.keys.filter { pid in
            guard pid != getpid() else { return false }
            var path = [CChar](repeating:0,count:4096)
            if proc_pidpath(pid,&path,UInt32(path.count)) > 0 && String(cString:path).hasPrefix(prefix) { return true }
            return workplace(pid)?.hasPrefix(prefix) == true
        }
    }
    /// After a game or setup: helpers it left behind. Wine ends them by itself, but a crash can leave some that take a little
    /// of the processor for days and keep a Mac without a fan warm. Only what started with that session, and only while no
    /// other one runs.
    static func sweep(since start: Date, under folder: URL = Installer.root, grace: TimeInterval = 10) {
        DispatchQueue.global(qos:.utility).asyncAfter(deadline:.now()+grace) {
            func left() -> [pid_t] { current() == 0 ? strays(under:folder,in:parents()).filter { (started($0) ?? .distantPast) >= start } : [] }
            for pid in left() { kill(pid,SIGTERM) }
            Thread.sleep(forTimeInterval:3)
            for pid in left() { kill(pid,SIGKILL) }
        }
    }
    /// When Silvex starts: helpers from a session that Silvex itself did not see the end of, after a crash or a forced quit.
    /// Not while anything there still runs a game, a shader build or a script, and never what began in the last minute.
    static func idle(under folder: URL, in parents: [pid_t:pid_t], now: Date = Date()) -> [pid_t] {
        let left = strays(under:folder,in:parents)
        let busy = left.contains { pid in
            var path = [CChar](repeating:0,count:4096)
            guard proc_pidpath(pid,&path,UInt32(path.count)) > 0 else { return true }
            let name = (String(cString:path) as NSString).lastPathComponent.lowercased()
            return [EngineName.file,EngineName.fileBefore].contains(where:name.contains) || ["sh","bash","zsh"].contains(name) || (started(pid) ?? now) > now.addingTimeInterval(-60)
        }
        return busy ? [] : left
    }
    static func clean(under folder: URL = Installer.root) {
        DispatchQueue.global(qos:.utility).async {
            guard current() == 0 else { return }
            let found = idle(under:folder,in:parents())
            guard !found.isEmpty else { return }
            for pid in found { kill(pid,SIGTERM) }
            Thread.sleep(forTimeInterval:3)
            let still = Set(idle(under:folder,in:parents()))
            for pid in found where still.contains(pid) && current() == 0 { kill(pid,SIGKILL) }
        }
    }
    /// Asks all of them to end, and after eight seconds ends what is left.
    static func stop(under folder: URL = Library.directory) {
        let first = current()
        guard first > 1 else { return }
        DispatchQueue.global(qos:.userInitiated).async {
            func all() -> [pid_t] {
                let parents = parents()
                let mine = current() == first ? family(of:first,in:parents) : []
                return mine + strays(under:folder,in:parents).filter { !mine.contains($0) }
            }
            for pid in all() { kill(pid,SIGTERM) }
            for _ in 0..<32 {
                usleep(250_000)
                if current() != first { return }
            }
            for pid in all() { kill(pid,SIGKILL) }
        }
    }
}
