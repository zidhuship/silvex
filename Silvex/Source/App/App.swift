// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import SwiftUI
import Combine

@main @MainActor final class SilvexApp: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    var window: NSWindow!
    private var waitPanel: NSPanel?
    private var waitSubscription: AnyCancellable?
    private var setupSubscription: AnyCancellable?
    private var languageSubscription: AnyCancellable?
    private var setupPanel: NSPanel?
    private var suspendKey: SuspendKey?
    private var suspendKeySubscription: AnyCancellable?
    private func showSetupProgress(_ visible: Bool) {
        guard visible else {
            setupPanel?.orderOut(nil)
            setupPanel = nil
            return
        }
        guard setupPanel == nil else { return }
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:398,height:208),
                            styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.fullScreenAuxiliary,.moveToActiveSpace]
        panel.contentView = NSHostingView(rootView:SetupMiniView(store:store))
        if let frame = (window.screen ?? NSScreen.main)?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x:frame.maxX-418,y:frame.maxY-18))
        }
        setupPanel = panel
        panel.orderFrontRegardless()
    }
    @objc private func didMinimize(_ notification: Notification) {
        if store.installing { store.showSetupPanel = true }
    }
    func showWaitPanel(_ visible: Bool) {
        guard visible else {
            waitPanel?.orderOut(nil)
            waitPanel = nil
            return
        }
        guard waitPanel == nil else { return }
        let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:398,height:137),
                            styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.fullScreenAuxiliary,.moveToActiveSpace]
        panel.contentView = NSHostingView(rootView:ShaderPanel(store:store))
        if let frame = window.screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x:frame.midX-199,y:frame.maxY-159))
        }
        waitPanel = panel
        panel.orderFrontRegardless()
    }
    var store: Store!
    static func main() {
        do { try run() }
        catch {
            FileHandle.standardError.write(Data(("Silvex: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func run() throws {
        let args = CommandLine.arguments
        if args.count == 3 && args[1] == "--backup-shaders" {
            guard let root = try Library.load().cacheRoot else { throw Problem("No shader cache is configured.") }
            let url = try ShaderCache.backup(root,into:URL(fileURLWithPath:args[2],isDirectory:true))
            let stats = try ShaderCache.measure(url)
            print("Verified",stats.files,"cache files,",stats.size,"in",url.lastPathComponent)
            return
        }
        if args.count == 2 && args[1] == "--check" {
            let lib = try Library.load()
            let job = try Job.make(lib, check:true)
            try Session.run(job) { _ in }
            print("Silvex setup checked. No game launched.")
            return
        }
        if args.count == 2 && args[1] == "--verify-library" {
            // Rehearse the upgrade only against a disposable copy.
            let fm = FileManager.default
            let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at:folder,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            defer { try? fm.removeItem(at:folder) }
            let copy = folder.appendingPathComponent("Library.json")
            try fm.copyItem(at:Library.file,to:copy)
            let before = try Library.load(from:copy)
            let after = try Library.openForUpgrade(at:copy)
            try after.save(to:copy)
            let reopened = try Library.load(from:copy)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            var expected = before
            expected.format = 2
            guard try encoder.encode(expected) == encoder.encode(reopened),
                  before.cacheRoot == reopened.cacheRoot else { throw Problem("Library round-trip mismatch.") }
            print("Verified \(before.games.count) library entries, paths, options and cache location in an isolated copy.")
            return
        }
        let app = NSApplication.shared
        if args.count == 3 && args[1] == "--artwork" {
            try artwork(URL(fileURLWithPath:args[2]))
            return
        }
        let delegate = SilvexApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let source = Bundle.main.bundleURL
        let home = FileManager.default.homeDirectoryForCurrentUser
        if AppInstall.isMisplaced(source,home:home) {
            AppInstall.explain()
            return
        }
        // --preview <page> [picture.png [height]]: example data only. With a file it draws its own window there and quits.
        let args = CommandLine.arguments
        if (3...5).contains(args.count), args[1] == "--preview" {
            store = Store(preview:true)
            store.language = ProcessInfo.processInfo.environment["SILVEX_LANGUAGE"].flatMap(Language.init) ?? .english
            store.page = Page.allCases.first { $0.rawValue.lowercased() == args[2] } ?? .play
            store.library.graphics = store.profile(.find(7))
            store.currentSave = SaveInfo(title:"00000000",name:"",made:Date(),saved:Date().addingTimeInterval(-300),saves:16,bytes:6_100_000)
            store.savesRead = true
            store.saveCopies = [("Before the last mission",.copy,-7200.0),("Alex, chapter 4",.added,-90000.0),("Automatic",.automatic,-600.0)].map { name,origin,ago in
                SaveCopyFile(url:URL(fileURLWithPath:"/" + name + ".svx"),info:SaveInfo(title:"00000000",name:name,made:Date(),saved:Date().addingTimeInterval(ago),saves:15,bytes:6_000_000,origin:origin),size:0) }
            store.mods = ModLibrary(URL(fileURLWithPath:ProcessInfo.processInfo.environment["SILVEX_MODS_FOLDER"] ?? "/var/empty/mods"))
            if args[2] == "live" {
                store.page = .setup
                store.setupProgress = SetupProgress(phase:.wine,title:"Compiling Wine",elapsed:535,quiet:1,completed:3191,total:5189,estimate:164)
                store.installing = true
                store.busy = "Setting up the engine…"
            }
            if args[2] == "installing" {
                store.page = .setup
                store.setupProgress = SetupProgress(packed:true,overall:46,phase:.wine,title:"Unpacking the engine",elapsed:9)
                store.installing = true
                store.busy = "Installing the engine…"
            }
            if args[2] == "benchmark" { store.page = .graphics; store.performanceOpen = true }
            if args[2] == "engine" {
                store.library = Library()
                store.packed = true
                store.absent = [.toolkit]
                store.page = .setup
            }
            if args[2] == "apps" {
                store.openApps = [OpenApp(id:1,name:"Browser",bytes:3_400_000_000,browser:true),OpenApp(id:2,name:"Chat",bytes:880_000_000,browser:false),OpenApp(id:3,name:"Music",bytes:410_000_000,browser:false)]
                store.appsToQuit = [1]
            }
            if args[2] == "space" {
                store.page = .setup
                store.space = [SpaceItem(id:"shaders",title:"Old shaders",detail:"Made for an earlier engine. The ones in use stay",files:[],bytes:2_400_000_000,trash:false),
                               SpaceItem(id:"logs",title:"Logs",detail:"Copy the log first if you still need help with a problem",files:[],bytes:480_000,trash:false),
                               SpaceItem(id:"autosaves",title:"Older save backups",detail:"The newest 3 of each game stay",files:[],bytes:61_000_000,trash:true)]
                store.spaceChosen = ["shaders"]
                store.spaceOpen = true
            }
            if args[2] == "welcome" { store.library = Library() }
            if args[2].hasPrefix("guide"), let step = Int(args[2].dropFirst(5)) {
                if step < 2 || step == 7 { store.library = Library() }
                store.library.automatic = true
                if step == 4 || step == 5 { store.library.engine = ""; store.packed = true; store.absent = [.toolkit] }
                if step == 5 { store.installing = true; store.busy = "Installing the engine…"; store.setupProgress = SetupProgress(packed:true); store.setupProgress.overall = 60 }
                store.guide = step == 7 ? 2 : min(4,step)
            }
            if args[2] == "search" { store.searching = true }
            if args[2] == "activity" || args[2] == "play" {
                let plays:[(Double,Double,Double,Double)] = [(0.1,42,10,40),(1.1,95,10,41),(2.2,30,11,42),(4.1,130,10,40),(5.1,55,12,44),(8.2,75,10,39),(9.1,20,11,41),(12.1,110,10,40)]
                store.library.edit { game in
                    for (ago,minutes,real,shown) in plays.reversed() {
                        var log = PlayLog(); log.date = Date().addingTimeInterval(-ago*86400); log.seconds = minutes*60; log.rendered = real; log.shown = shown; log.set = "Steady 40"
                        game.keep(log)
                    }
                }
                store.cache = CacheSummary(files:18_240,bytes:3_900_000_000)
            }
            if let topic = GraphicsTopic.allCases.first(where:{ "\($0)" == ProcessInfo.processInfo.environment["SILVEX_TOPIC"] }) { store.topicShown = topic }
            if args[2] == "earlier" { store.earlier = Earlier.allCases }
        } else { store = Store() }
        let screen = NSHostingView(rootView:Dashboard(store:store))
        window = NSWindow(contentRect:NSRect(origin:.zero,size:Dashboard.size),styleMask:[.titled,.miniaturizable,.closable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title = "Silvex"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // An empty toolbar moves the window buttons inside the sidebar's round corner.
        window.toolbar = NSToolbar(identifier:"Silvex")
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.appearance = NSAppearance(named:.darkAqua)
        window.backgroundColor = NSColor(srgbRed:26/255,green:26/255,blue:25/255,alpha:1)
        window.isReleasedWhenClosed = false
        window.contentMinSize = Dashboard.smallest
        window.collectionBehavior = .fullScreenPrimary
        window.isMovableByWindowBackground = true
        window.contentView = screen
        window.center()
        if !store.isPreview { window.setFrameAutosaveName("Silvex") }
        waitSubscription = store.$waiting.removeDuplicates().sink { [weak self] show in
            self?.showWaitPanel(show)
        }
        setupSubscription = store.$showSetupPanel.removeDuplicates().sink { [weak self] show in
            self?.showSetupProgress(show)
        }
        // Option-Command-S suspends and resumes from inside the game, which has the keyboard then.
        if !store.isPreview {
            suspendKey = SuspendKey { [weak self] in self?.store.pressedSuspendKey() }
            suspendKeySubscription = store.$tracking.removeDuplicates().sink { [weak self] playing in self?.suspendKey?.listen(playing) }
        }
        NotificationCenter.default.addObserver(self,selector:#selector(didMinimize(_:)),
                                                name:NSWindow.didMiniaturizeNotification,object:window)
        buildMenu()
        languageSubscription = store.$language.dropFirst().receive(on:DispatchQueue.main).sink { [weak self] _ in self?.buildMenu() }
        NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] event in
            guard let self, event.window == self.window, NSApp.modalWindow == nil,
                  self.store.page == .play, !self.store.searching, self.store.guide == nil, !self.store.locked,
                  event.modifierFlags.intersection([.command,.option,.control,.shift]).isEmpty,
                  let digit = Int(event.charactersIgnoringModifiers ?? ""), (0...self.store.picks.count).contains(digit),
                  self.store.game?.supportsTuning != false else { return event }
            self.store.pick(digit == 0 ? 0 : self.store.picks[digit-1])
            return nil
        }
        if store.isPreview, args.count > 3 {
            window.setContentSize(NSSize(width:Dashboard.size.width,height:args.count > 4 ? Double(args[4]) ?? Dashboard.size.height : Dashboard.size.height))
            DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                if let view = self.window.contentView, let picture = view.bitmapImageRepForCachingDisplay(in:view.bounds) {
                    view.cacheDisplay(in:view.bounds,to:picture)
                    try? picture.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:args[3]))
                }
                exit(0)
            }
            window.orderBack(nil)
            return
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        openWaitingFiles()
    }
    /// Every command is in the menu bar as well, where macOS lists and searches it.
    private func buildMenu() {
        let menu = NSMenu()
        func add(_ title:String,_ items:[NSMenuItem]) {
            let part = NSMenu(title:tr(title))
            items.forEach(part.addItem)
            menu.addItem(withTitle:tr(title),action:nil,keyEquivalent:"").submenu = part
        }
        func system(_ title:String,_ action:Selector,_ key:String = "",_ mask:NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title:tr(title),action:action,keyEquivalent:key)
            item.keyEquivalentModifierMask = mask
            return item
        }
        func own(_ title:String,_ key:String = "",_ mask:NSEvent.ModifierFlags = .command,when:@escaping (Store) -> Bool = { _ in true },_ run:@escaping (Store) -> Void) -> NSMenuItem {
            let item = system(title,#selector(runCommand(_:)),key,mask)
            item.target = self
            item.representedObject = Command(when:when,run:run)
            return item
        }
        let line = NSMenuItem.separator
        add("Silvex",[system("About Silvex",#selector(NSApplication.orderFrontStandardAboutPanel(_:))),own("Check for Updates…") { $0.show(.setup); $0.checkForUpdate() },line(),
                      own("Settings…",",") { $0.show(.setup) },line(),
                      system("Hide Silvex",#selector(NSApplication.hide(_:)),"h"),system("Quit Silvex",#selector(NSApplication.terminate(_:)),"q")])
        add("Game",[own("Play","\r",when:{ !$0.locked }) { $0.launch() },own("Stop",".",when:{ $0.stoppable }) { $0.stop() },
                    own("Suspend",when:{ $0.suspendable }) { $0.suspend() },own("Resume",when:{ $0.resumable }) { $0.resume() },line(),
                    own("Add a Game…","n",when:{ !$0.locked }) { $0.add() },own("Rename…",when:{ !$0.locked && $0.game != nil }) { $0.rename() },line(),
                    own("Keep a Copy…",when:{ !$0.locked && $0.currentSave != nil }) { $0.show(.saves); $0.keepSave() },
                    own("Add a Save…",when:{ !$0.locked && $0.modernEngine }) { $0.show(.saves); $0.pickSave() },
                    own("Add a Mod…",when:{ !$0.locked && $0.modernEngine }) { $0.show(.mods); $0.pickMod() }])
        add("Edit",[system("Cut",#selector(NSText.cut(_:)),"x"),system("Copy",#selector(NSText.copy(_:)),"c"),system("Paste",#selector(NSText.paste(_:)),"v"),system("Select All",#selector(NSText.selectAll(_:)),"a")])
        add("View",[own("Search","k") { $0.searching.toggle() },line()] + Page.allCases.enumerated().map { i,page in own(page.rawValue,"\(i+1)") { $0.searching = false; $0.show(page) } }
            + [line(),system("Enter Full Screen",#selector(NSWindow.toggleFullScreen(_:)),"f",[.command,.control])])
        add("Window",[system("Minimize",#selector(NSWindow.performMiniaturize(_:)),"m"),system("Zoom",#selector(NSWindow.performZoom(_:))),system("Close",#selector(NSWindow.performClose(_:)),"w")])
        add("Help",[own("Open Guide") { _ in Links.open(Links.guide) },own("Run Setup Again",when:{ !$0.locked }) { $0.openGuide() },line(),
                    own("Get Help on Telegram…") { _ in Links.open(Links.help) },own("Buy Me a Coffee…") { _ in Links.open(Links.coffee) }])
        NSApp.mainMenu = menu
    }
    private final class Command { let when:(Store) -> Bool; let run:(Store) -> Void; init(when:@escaping (Store) -> Bool,run:@escaping (Store) -> Void) { self.when = when; self.run = run } }
    @objc private func runCommand(_ item:NSMenuItem) {
        guard let command = item.representedObject as? Command else { return }
        window.makeKeyAndOrderFront(nil)
        command.run(store)
    }
    /// The first setup has the window to itself, and so has an open dialog.
    func validateMenuItem(_ item:NSMenuItem) -> Bool {
        guard let command = item.representedObject as? Command else { return true }
        return store.guide == nil && window.attachedSheet == nil && command.when(store)
    }
    // A .svx file, opened in Finder. When that starts Silvex, the file comes before there is anything to show it in.
    private var filesToOpen = [URL]()
    func application(_ application:NSApplication,open urls:[URL]) {
        let saves = urls.filter { $0.isFileURL }
        guard let store, window != nil, store.guide == nil else { filesToOpen += saves; return }
        window.makeKeyAndOrderFront(nil)
        store.addSaves(saves)
    }
    private func openWaitingFiles() {
        guard !filesToOpen.isEmpty, let store, !store.isPreview else { return }
        let files = filesToOpen
        filesToOpen = []
        DispatchQueue.main.asyncAfter(deadline:.now()+0.6) { store.addSaves(files) }
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        window?.makeKeyAndOrderFront(nil)
        return true
    }
    func applicationDidBecomeActive(_ notification:Notification) { store?.checkSteps(); if store?.guide == nil { openWaitingFiles() } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { store?.locked == false }
    func applicationShouldTerminate(_ sender:NSApplication) -> NSApplication.TerminateReply {
        // A suspended game needs nothing of Silvex. It stays as it is, and the next Silvex finds it.
        if store?.held == .suspended {
            // Not for a restart or a logout, which would end the game: Silvex says no, as an app with unsaved work does.
            let why = NSAppleEventManager.shared().currentAppleEvent?.attributeDescriptor(forKeyword:0x7768_793F)?.enumCodeValue
            if Suspend.endsSession(why) {
                window.makeKeyAndOrderFront(nil)
                store.problem = "A game is suspended, and a restart would end it. Resume it and save, or stop it, then restart."
                return .terminateCancel
            }
            store.leaveSuspended()
            return .terminateNow
        }
        if store?.locked == true {
            window.makeKeyAndOrderFront(nil)
            store.problem = "Finish the current session before quitting Silvex. You can minimize the window."
            return .terminateCancel
        }
        return .terminateNow
    }
    // Renders only example data, never a user's library or monitor readings.
    static func artwork(_ dir: URL) throws {
        let fm = FileManager.default
        let iconset = dir.appendingPathComponent("Silvex.iconset")
        try fm.createDirectory(at:iconset,withIntermediateDirectories:true)
        func write<V:View>(_ view: V, scale:CGFloat, file:URL) throws {
            let renderer = ImageRenderer(content:view)
            renderer.scale = scale
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {
                throw Problem("Unable to render \(file.lastPathComponent)")
            }
            try data.write(to:file,options:.atomic)
        }
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let side=CGFloat(size)
                let icon = SilvexMark().frame(width:side*0.82,height:side*0.82).frame(width:side,height:side)
                let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
                try write(icon,scale:CGFloat(scale),file:iconset.appendingPathComponent(name))
            }
        }
    }
}
