// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct HomePage: View {
    @ObservedObject var store: Store
    private var playTitle: String {
        if store.installing { return store.setupProgress.title }
        // The game an hour or a day ago was suspended at goes on from this button, also after Silvex was quit meanwhile.
        if store.held != .playing { return store.held == .suspended ? "Resume" : store.held == .suspending ? "Suspending" : "Resuming" }
        if store.locked { return store.busy }
        if store.game == nil { return "Add a Game" }
        if store.needsMetalUpdate || store.timingRequired || store.unfinishedEngine { return "Update and Play" }
        return store.needsEngine ? "Set Up and Play" : "Play"
    }
    private var gameSwitcher: some View {
        let winGames = store.allWindowsGames
        return Menu {
            if !store.library.games.isEmpty {
                Section(tr("Console Game")) {
                    ForEach(store.library.games) { g in
                        Button {
                            store.select(g)
                        } label: {
                            Label(g.shownTitle, systemImage: g.id == store.game?.id ? "checkmark" : "gamecontroller.fill")
                        }
                    }
                }
            }
            if !winGames.isEmpty {
                Section(tr("Windows Game")) {
                    ForEach(winGames, id: \.program.id) { entry in
                        Button {
                            store.openWindowsGame(entry.program, in: entry.bottle)
                        } label: {
                            Label("\(entry.program.name) (\(entry.bottle.name))", systemImage: "shippingbox.fill")
                        }
                    }
                }
            }
            Divider()
            Button(tr("Console Game")) { store.addConsoleGame() }
            Button(tr("Windows Game")) { store.addWindowsGame() }
        } label: {
            Label(tr("Change Game"), systemImage: "arrow.left.arrow.right")
        }
        .menuStyle(.button).buttonStyle(GlassStyle(size:.large)).disabled(store.locked)
    }
    private var actions:some View {
        HStack(spacing:14) {
            Button { if store.held == .suspended { store.resume() } else { store.launch() } } label: {
                Label(tr(playTitle),systemImage:store.held == .suspended ? "play.fill" : store.locked ? "hourglass" : store.game == nil ? "plus":"play.fill")
            }.buttonStyle(GlassStyle(blue:true,size:.large))
                .disabled(store.locked && !store.resumable)
            if store.held == .suspending || store.held == .resuming { ProgressView().controlSize(.small).accessibilityLabel(tr(playTitle)) }
            if store.tracking || store.installing { StopButton(store:store) }
            if store.tracking { SuspendButton(store:store) }
            if !store.library.games.isEmpty || !store.allWindowsGames.isEmpty {
                gameSwitcher
            }
            if store.game != nil {
                Menu {
                    Button(tr("Rename…")) { store.rename() }
                    if store.game?.linked != true {
                        Button(tr("Locate…")) { store.locate() }
                        if let path = store.game?.path { Button(tr("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath:path)]) } }
                    }
                    Divider()
                    if store.scene != nil { Button(tr("Remove This Picture")) { store.setScene(kept:false) } }
                    Button(tr("Game Settings…")) { store.page = .setup }
                } label: { Image(systemName:"ellipsis") }
                    .menuStyle(.button).buttonStyle(GlassStyle(size:.large,round:true)).menuIndicator(.hidden).disabled(store.locked).help(tr("Game options")).accessibilityLabel(tr("Game options"))
                if store.game?.supportsTuning != false {
                    Toggle(tr("Full screen"),isOn:Binding(get:{store.library.options.fullscreen == true},set:{store.library.options.fullscreen = $0}))
                        .toggleStyle(.switch).font(.system(size:14,weight:.medium)).padding(.leading,10).disabled(store.locked)
                }
            } else {
                if store.needsEngine {
                    Button(tr("Get the Engine")) { store.page = .setup }.buttonStyle(GlassStyle(size:.large)).disabled(store.locked)
                }
                Button(tr("Windows Game")) { store.addWindowsGame() }.buttonStyle(GlassStyle(size:.large)).disabled(store.locked)
                Text(tr:store.needsEngine ? "You need both to play." : "Choose its folder or main .exe.").font(.system(size:14)).foregroundStyle(Color.soft).padding(.leading,6)
            }
        }
    }
    private func tile<Content:View>(_ title:String,_ symbol:String,_ color:UInt32,link:String? = nil,open:@escaping () -> Void = {},@ViewBuilder content:()->Content) -> some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:9) {
                Picture(symbol:symbol,color:Color(rgb:color),size:24)
                Text(tr:title).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.soft).lineLimit(1)
                Spacer(minLength:4)
                if let link {
                    Button(action:open) { HStack(spacing:4) { Text(tr:link); Image(systemName:"chevron.forward").font(.system(size:9,weight:.bold)) }.contentShape(Rectangle()) }
                        .buttonStyle(.plain).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.paper.opacity(0.85))
                }
            }.padding(.bottom,7)
            content()
        }.padding(16).frame(maxWidth:.infinity,alignment:.leading).frame(height:134,alignment:.top).clipped().card(18)
    }
    /// Which frames the game renders and which are made.
    private func bars(_ frames:Int) -> some View {
        HStack(spacing:3) {
            ForEach(0..<24,id:\.self) { i in Capsule().fill(i % max(1,frames) == 0 ? Color.paper:Color.paper.opacity(0.18)).frame(maxWidth:.infinity).frame(height:5) }
        }.padding(.top,7).accessibilityHidden(true)
    }
    private var picture:some View {
        let config = store.library.graphics
        return tile(store.library.automatic ? "Graphics, chosen for this Mac" : "Graphics","display",0x5670FF,link:"Adjust",open:{ store.page = .graphics }) {
            Text(tr:config.title).font(.system(size:20,weight:.semibold)).lineLimit(1)
            Text(tr:"\(config.render) to \(config.output.name)" + (config.fg ? ", \(config.frames)x frames" : ", no made frames")).font(.system(size:12)).monospacedDigit().foregroundStyle(Color.soft).lineLimit(1)
            bars(config.fg ? config.frames : 1)
        }
    }
    private var session:some View {
        tile(store.tracking ? "Now" : "Last session","clock.fill",0xFF9F0A,link:"History",open:{ store.page = .activity }) {
            if store.tracking, store.held != .playing {
                Text(tr:store.held == .resuming ? "Resuming" : store.held == .suspending ? "Suspending" : "Suspended").font(.system(size:20,weight:.semibold))
                Text(tr:store.held == .suspended ? "For " + Suspend.length(since:store.heldSince ?? Date()) + ". The game holds this frame." : "The game goes on from the same frame.")
                    .font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
                // The game's icon stays in the Dock unless the engine took it away, and looks like Silvex's own.
                let dock = store.held == .suspended && !store.hiddenByEngine
                if dock { Text(tr:Suspend.dockNote).font(.system(size:11,weight:.medium)).foregroundStyle(Color.orange).lineLimit(2).help(tr(Suspend.dockNote)) }
                if store.held == .suspended, let warning = store.restartWarning {
                    Text(tr:warning).font(.system(size:11,weight:.medium)).foregroundStyle(Color.orange).lineLimit(dock ? 1 : 2).help(tr(warning))
                } else if store.held == .suspended, !dock {
                    Text(tr:store.clockHeld ? "Its clock stands still." : "Not a save, and gone if the Mac restarts.").font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
                }
            } else if store.tracking, let sample = store.sample {
                Text(tr:String(format:"%.0f FPS on screen",sample.total)).font(.system(size:20,weight:.semibold)).monospacedDigit()
                Text(tr:String(format:"%.0f rendered by the game",sample.real)).font(.system(size:12)).monospacedDigit().foregroundStyle(Color.soft)
                if let steady = store.steady {
                    if steady.memoryLow {
                        Button(tr("Memory is low. Close apps…")) { store.freeMemory() }.buttonStyle(.plain).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.accentBlue)
                    } else if steady.level > 0 {
                        Text(tr:"Lighter world, step \(steady.level) of \(SteadyPlay.highest)").font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
                    }
                }
            } else if store.tracking, let ahead = store.ahead {
                Text(tr:"\(Int(ahead.fraction * 100))%").font(.system(size:20,weight:.semibold)).monospacedDigit()
                Text(tr:"Getting shaders ready").font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
                ProgressView(value:ahead.fraction).progressViewStyle(.linear)
            } else if store.tracking {
                Text(tr:"Starting").font(.system(size:20,weight:.semibold))
                Text(tr:store.readyLabel).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
            } else if let last = store.game?.lastPlay {
                Text(tr:String(format:"%.0f FPS on screen",last.shown)).font(.system(size:20,weight:.semibold)).monospacedDigit()
                Text(tr:last.date.formatted(.relative(presentation:.named).locale(store.language.dates)) + ", " + PlayLog.length(last.seconds)).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(1)
                if let total = store.game?.playTime { Text(tr:PlayLog.length(total) + " in all").font(.system(size:12)).foregroundStyle(Color.soft) }
            } else {
                Text(tr:"Not played yet").font(.system(size:20,weight:.semibold))
                Text(tr:"Your frame rate and play time show up here.").font(.system(size:12)).foregroundStyle(Color.soft)
            }
        }
    }
    private var ready:some View {
        tile("Shaders","square.3.layers.3d",0x30B158,link:"Details",open:{ store.page = .shaders; store.scanCache() }) {
            if store.tracking, let tick = store.shaders.latest, tick.left > 0 {
                Text(tr:"\(tick.left.formatted()) left").font(.system(size:20,weight:.semibold)).monospacedDigit()
                ProgressView(value:store.shaders.fraction).progressViewStyle(.linear)
            } else {
                Text(tr:(store.cache?.files ?? 0) > 0 ? "\(store.cache!.files.formatted()) saved" : "None saved yet").font(.system(size:20,weight:.semibold)).monospacedDigit()
                Text(tr:(store.cache?.files ?? 0) > 0 ? "\(store.cache!.size) on this Mac" : "The first start builds them. It is slow once.").font(.system(size:12)).foregroundStyle(Color.soft)
            }
        }
    }
    private var deck:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack(spacing:14) {
                ModePicker(store:store)
                Spacer(minLength:0)
                if store.needsAudioUpdate || store.needsSmoothUpdate || store.needsSteadyUpdate || store.needsPerformanceUpdate || store.outdated || store.engineUpdate != nil {
                    Button(tr("Update the Engine")) { store.page = .setup }.glassButton()
                }
            }
            HStack(alignment:.top,spacing:12) { picture; session; ready }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            Spacer()
            Text(tr:store.readyLabel).font(.system(size:15,weight:.medium)).foregroundStyle(store.scene == nil ? Color.soft : Color.paper).lineLimit(1)
            Text(verbatim:(store.game?.shownTitle ?? tr("Bring your own game")) + "\u{2009}")
                .font(.system(size:store.game == nil ? 48:84,weight:.bold)).tracking(-2.8).lineLimit(1).minimumScaleFactor(0.4)
            actions.padding(.top,14).padding(.bottom,26)
            deck
            LogPanel(store:store).padding(.top,12)
        }.shadow(color:.black.opacity(store.scene == nil ? 0:0.35),radius:14,y:2)
            .padding(.leading,30).padding(.trailing,24).padding(.bottom,20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
    }
}

/// Below the cards: whether everything is ready, or what the game says while it runs.
struct LogPanel:View {
    @ObservedObject var store:Store
    @LocalState private var copied = false
    private var lines:[String] { store.logLines }
    private var log:Bool { store.isPreview ? store.locked:store.logOpen }
    private func tab(_ name:String,_ value:Bool) -> some View {
        Button { store.logOpen = value } label: { Text(tr:name).font(.system(size:14,weight:.semibold)).foregroundStyle(log == value ? Color.paper:Color.soft).frame(height:34).contentShape(Rectangle()) }
            .buttonStyle(.plain).accessibilityAddTraits(log == value ? .isSelected:[])
    }
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack(spacing:20) {
                tab("Ready check",false)
                tab("Log",true)
                if log, !lines.isEmpty { Text(tr:store.locked ? "Recording" : "Last session").font(.system(size:12)).foregroundStyle(Color.soft) }
                Spacer(minLength:12)
                if log { Button {
                    let board = NSPasteboard.general
                    board.clearContents()
                    board.setString(store.isPreview ? lines.joined(separator:"\n") : store.log.short(),forType:.string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline:.now()+2) { copied = false }
                } label: { Label(tr(copied ? "Copied" : "Copy Log"),systemImage:copied ? "checkmark":"doc.on.doc") }
                    .glassButton().disabled(lines.isEmpty).help(tr("Copies the log for the Silvex group on Telegram. Your name, folders and the game's name are left out.")) }
            }.frame(height:34)
            if !log { ReadyList(store:store) }
            else if lines.isEmpty {
                Text(tr:"Nothing yet. The log fills by itself when you play.").font(.system(size:12)).foregroundStyle(Color.soft).frame(maxWidth:.infinity,minHeight:78,alignment:.topLeading)
            } else {
                ScrollView {
                    Text(verbatim:lines.joined(separator:"\n")).font(.system(size:11,design:.monospaced)).foregroundStyle(Color.paper.opacity(0.82)).lineSpacing(2)
                        .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }.defaultScrollAnchor(.bottom).frame(height:78).environment(\.layoutDirection,.leftToRight)
            }
        }.padding(.horizontal,18).padding(.top,8).padding(.bottom,12).card(18)
    }
}

/// Ends a game or a setup that no longer answers.
struct StopButton:View {
    @ObservedObject var store:Store
    var body:some View {
        Button { store.stop() } label: { Image(systemName:"stop.fill") }
            .buttonStyle(GlassStyle(size:.large,round:true)).disabled(!store.stoppable).help(tr("Stop")).accessibilityLabel(tr("Stop"))
    }
}

/// Stops a running game where it is, and lets it go on from the same frame. Not a save.
struct SuspendButton:View {
    @ObservedObject var store:Store
    var body:some View {
        let held = store.held == .suspended || store.held == .resuming
        return Button { store.toggleSuspend() } label: { Image(systemName:held ? "playpause.fill" : "pause.fill") }
            .buttonStyle(GlassStyle(size:.large,round:true)).disabled(!(store.suspendable || store.resumable))
            .help(tr(held ? "Resume from the frame the game was suspended at" : "Suspend: the game stops at this frame until you resume it. Not a save."))
            .accessibilityLabel(tr(held ? "Resume" : "Suspend"))
    }
}

/// Automatic, or one of the presets by hand.
struct ModePicker:View {
    @ObservedObject var store:Store
    private static func hint(_ id:Int) -> String {
        if id == 0 { return "Silvex picks what suits this Mac. Press 0." }
        if id == 40 { return "Aims at 40 frames a second on screen, with fewer pictures to make than 60" }
        let preset = Preset.find(id)
        return "\(preset.hint) Press \(preset.position)."
    }
    var body:some View {
        let selected = store.picked
        let names = store.picks.map { id in (id,id == 40 ? "Steady 40" : Preset.find(id).name) }
        return HStack(spacing:12) {
            GlassPicker(choices:[(0,"Automatic")] + names,
                        selected:Binding(get:{ selected },set:{ id in
                            if let id { store.pick(id) }
                        }),height:36,size:14,
                        hint:Self.hint)
                .disabled(store.locked || store.game?.supportsTuning == false)
            if selected == nil {
                // Left out where there is no room, rather than one letter under the other.
                ViewThatFits(in:.horizontal) {
                    Text(tr:"Your own").font(.system(size:13,weight:.medium)).foregroundStyle(Color.accentBlue).lineLimit(1).fixedSize()
                    Color.clear.frame(width:0,height:0)
                }
            }
        }
    }
}
