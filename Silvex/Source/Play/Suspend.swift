// SPDX-License-Identifier: GPL-3.0-or-later
import Darwin
import Foundation

/// A running game stopped where it is, with its frame and all of its state still in memory, and let go on later. Not a save:
/// nothing is written that a later start could read, and it ends with the game's process, so with a restart of the Mac.
/// Silvex itself may quit meanwhile: the next Silvex finds the game by the record here and takes it on.
///
/// macOS stops every process of the game and lets them run again. The game's code runs as it is inside Wine, with its threads,
/// waits and files held by Wine and macOS, so no file could bring them back in another process.
enum Suspend {
    enum Phase: Equatable { case playing, suspending, suspended, resuming }
    enum Event { case ask, stopped, failed, wake, frame, late, ended, found }
    /// What a phase becomes. Anything out of turn changes nothing, so a second press or a late answer does no harm.
    static func next(_ phase: Phase,_ event: Event) -> Phase {
        switch (phase,event) {
        case (_,.ended): .playing
        case (.playing,.ask): .suspending
        // A game that an earlier Silvex left suspended.
        case (.playing,.found): .suspended
        case (.suspending,.stopped): .suspended
        case (.suspending,.failed): .playing
        case (.suspended,.wake): .resuming
        // The first frame rate after it says the game draws again. Without one, such as in a menu that reports none, time does.
        case (.resuming,.frame), (.resuming,.late): .playing
        default: phase
        }
    }
    /// The engine holds the game's clock on this line of the file it reads during play, where it knows how.
    static func live(_ phase: Phase) -> String { phase == .suspending || phase == .suspended ? "hold=1\n" : "" }
    /// What the engine says when the clock stands, and when it runs again.
    static func heard(_ line: String) -> Bool? {
        line.contains("SILVEX_HOLD on") ? true : line.contains("SILVEX_HOLD off") ? false : nil
    }
    /// Whether the engine in this folder takes its own window and its place in the Dock away when it holds, and says so.
    /// Not on the main thread.
    static func answers(engine: String) -> Bool { !engine.isEmpty && Installer.knows("SILVEX_HOLD_WINDOW",engine:engine) }
    /// What the engine said last, told on one thread and asked on another.
    final class Answer: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false
        var value: Bool {
            get { lock.lock(); defer { lock.unlock() }; return on }
            set { lock.lock(); on = newValue; lock.unlock() }
        }
    }

    // MARK: Which processes, and in which order

    /// Wine's server answers every other process of the game. Stopped before them, one of them could wait for an answer while
    /// it holds something a third one needs.
    static func isServer(_ name: String) -> Bool { name.lowercased().hasPrefix("wineserver") }
    /// The order to stop in: the game and its helpers, then Wine's server. They run again in the opposite order.
    static func order(_ pids: [pid_t], names: [pid_t:String]) -> [pid_t] {
        var seen = Set<pid_t>()
        let all = pids.filter { $0 > 1 && $0 != getpid() && seen.insert($0).inserted }
        return all.filter { !isServer(names[$0] ?? "") } + all.filter { isServer(names[$0] ?? "") }
    }
    static func name(_ pid: pid_t) -> String {
        var path = [CChar](repeating:0,count:4096)
        guard proc_pidpath(pid,&path,UInt32(path.count)) > 0 else { return "" }
        return (String(cString:path) as NSString).lastPathComponent
    }
    /// Whether macOS holds a process stopped.
    static func isStopped(_ pid: pid_t) -> Bool {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        return proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size) == size && info.pbi_status == 4
    }

    // MARK: What is kept on disk while a game is suspended

    /// Enough to let the game go on without the Silvex that stopped it: after Silvex quit, or ended without being asked.
    struct Held: Codable, Equatable {
        struct One: Codable, Equatable { var pid: pid_t; var started: Double }
        /// The Silvex that stopped them.
        var launcher: pid_t
        var since: Date
        /// In the order they run again. With the time each began, so that a number macOS gave to another program later is
        /// never taken for the game.
        var pids: [One]
        /// The first process of the game, which the session ends with.
        var root: One?
        /// The engine took its window and its place in the Dock away by itself, and brings them back by itself.
        var byEngine: Bool?
    }
    static let file = Library.directory.appendingPathComponent("Suspended.json")
    static func read(_ url: URL = file) -> Held? {
        (try? Data(contentsOf:url)).flatMap { try? JSONDecoder().decode(Held.self,from:$0) }
    }
    static func same(_ one: Held.One) -> Bool {
        Running.started(one.pid).map { abs($0.timeIntervalSince1970 - one.started) < 0.01 } == true
    }

    // MARK: Stopping and going on

    /// Stops the game Silvex runs and everything of the engine beside it, and writes down what it stopped. Looks again until
    /// nothing new turns up, for a helper that began in between. Nil when there was nothing to stop.
    static func stop(root: pid_t, under folder: URL = Library.directory, record: URL = file, byEngine: Bool = false) -> Held? {
        var stopped = [pid_t]()
        for _ in 0..<4 {
            let parents = Running.parents()
            let found = Running.family(of:root,in:parents) + Running.strays(under:folder,in:parents)
            let new = order(found.filter { !stopped.contains($0) },names:Dictionary(found.map { ($0,name($0)) }) { a,_ in a })
            if new.isEmpty { break }
            for pid in new where kill(pid,SIGSTOP) == 0 { stopped.append(pid) }
            usleep(20_000)
        }
        let names = Dictionary(stopped.map { ($0,name($0)) }) { a,_ in a }
        let back = Array(order(stopped,names:names).reversed())
        let held = Held(launcher:getpid(),since:Date(),pids:back.compactMap { pid in Running.started(pid).map { .init(pid:pid,started:$0.timeIntervalSince1970) } },
                        root:Running.started(root).map { .init(pid:root,started:$0.timeIntervalSince1970) },byEngine:byEngine ? true : nil)
        guard !held.pids.isEmpty else { return nil }
        guard (try? JSONEncoder().encode(held).write(to:record,options:.atomic)) != nil else {
            wake(held)
            return nil
        }
        return held
    }
    /// Lets them run again, Wine's server first. Only what is still the process that was stopped. How many were stopped.
    @discardableResult static func wake(_ held: Held) -> Int {
        var count = 0
        for one in held.pids where same(one) {
            if isStopped(one.pid) { count += 1 }
            kill(one.pid,SIGCONT)
        }
        return count
    }
    /// The game goes on, and nothing is left to recover.
    @discardableResult static func resume(record: URL = file) -> Int {
        guard let held = read(record) else { return 0 }
        let count = wake(held)
        try? FileManager.default.removeItem(at:record)
        return count
    }
    /// What an earlier Silvex left behind.
    enum Left: Equatable {
        case nothing
        /// A record of a game that is no longer there: the Mac restarted, the player logged out, or the game was ended.
        case gone
        /// The game is there. Stopped, or running after something else let it go on.
        case held(Held,stopped: Bool)
    }
    /// When Silvex starts. A record without its game is cleared, and what is left of that game runs again, to end by itself.
    static func left(record: URL = file) -> Left {
        guard FileManager.default.fileExists(atPath:record.path) else { return .nothing }
        guard let held = read(record), let root = held.root, same(root) else {
            resume(record:record)
            try? FileManager.default.removeItem(at:record)
            return .gone
        }
        return .held(held,stopped:isStopped(root.pid))
    }

    // MARK: The window

    enum Window: Equatable { case hidden, refused, late, none }
    /// The game's window leaves the screen before its processes are stopped: a stopped app cannot take its window away, and
    /// would leave a picture that answers nothing. `hide` asks, `hidden` says whether it is gone. Waits no longer than
    /// `limit`, and at least `least`, which the engine needs to hold the clock. Then `stop`, whatever became of the window.
    static func hideThenStop<T>(hide: (() -> Bool)?, hidden: () -> Bool, least: TimeInterval = 0.4, limit: TimeInterval = 2, settle: TimeInterval = 0.15,
                                step: TimeInterval = 0.05, now: () -> Date = Date.init, sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval:$0) },
                                stop: () -> T) -> (T,Window) {
        let start = now()
        var window = Window.none
        if let hide {
            window = hide() ? .late : .refused
            while window == .late, now().timeIntervalSince(start) < limit {
                if hidden() { window = .hidden; sleep(settle) } else { sleep(step) }
            }
        }
        let left = least - now().timeIntervalSince(start)
        if left > 0 { sleep(left) }
        return (stop(),window)
    }
    /// With an engine that takes its window away by itself, and says when it has: `stop` right after it said so, and nobody
    /// asks macOS to hide anything. `heard` is its answer. One that says nothing within `limit` gets `otherwise`, which is
    /// given the time waited so far: the way above. An engine that cannot answer is not waited for at all.
    /// The window is nil when the engine took it.
    static func answerThenStop<T>(answers: Bool, heard: () -> Bool, limit: TimeInterval = 2, settle: TimeInterval = 0.05, step: TimeInterval = 0.02,
                                  now: () -> Date = Date.init, sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval:$0) },
                                  stop: () -> T, otherwise: (TimeInterval) -> (T,Window)) -> (T,Window?) {
        let start = now()
        guard answers else { return otherwise(0) }
        while now().timeIntervalSince(start) < limit {
            if heard() { sleep(settle); return (stop(),nil) }
            sleep(step)
        }
        return otherwise(now().timeIntervalSince(start))
    }
    /// The stopped game keeps its icon in the Dock unless the engine took it away. It has the name of the game's window, and
    /// quitting it there ends the game.
    static let dockNote = "The Dock icon “Silvex Launcher” is this game. Do not quit it."

    // MARK: A Mac that restarts by itself

    /// The switch in Software Update that lets macOS restart the Mac by itself, at night, to install an update. A suspended
    /// game is in memory only and would be gone in the morning. Nil when none is on, or when the settings cannot be read.
    static func restartRisk(_ settings: [String:Any]? = NSDictionary(contentsOfFile:"/Library/Preferences/com.apple.SoftwareUpdate.plist") as? [String:Any]) -> String? {
        func on(_ key: String) -> Bool { (settings?[key] as? NSNumber)?.boolValue == true }
        if on("AutomaticallyInstallMacOSUpdates") { return "Install macOS updates" }
        if on("CriticalUpdateInstall") { return "Install Security Responses and system files" }
        return nil
    }
    static func warning(_ risk: String?) -> String? {
        risk.map { "macOS may restart for an update and end this game. Turn off “\($0)” in Software Update." }
    }
    /// Why macOS asks Silvex to quit, as the quit event says it: logging out, restarting or shutting down. With a suspended
    /// game Silvex says no to these, which stops a restart that asks. One that does not ask ends the game all the same.
    static func endsSession(_ reason: OSType?) -> Bool {
        // 'logo', 'rlgo', 'rrst', 'rest', 'rsdn', 'shut'
        reason.map { [0x6C6F_676F,0x726C_676F,0x7272_7374,0x7265_7374,0x7273_646E,0x7368_7574].contains($0) } == true
    }

    /// For how long, in words for a label.
    static func length(since: Date, now: Date = Date()) -> String {
        let minutes = max(0,Int(now.timeIntervalSince(since))) / 60
        return minutes < 1 ? "less than a minute" : minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
