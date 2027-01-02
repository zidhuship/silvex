// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI
import UniformTypeIdentifiers

struct ModsPage: View {
    @ObservedObject var store:Store
    @LocalState private var over = false
    private func detail(_ mod:Mod) -> String {
        if store.mods.lacksHost(mod) { return "Needs ViceHook. Add its ViceHook.dll here too." }
        if store.modUpdates.contains(mod.id) { return "Newer files are where you keep it. Refresh to use them." }
        if !mod.enabled { return "Off" }
        switch mod.last {
        case .loaded: return "Loaded in the last game"
        case .failed: return "The engine could not load it in the last game"
        case nil: return mod.version.map { "Version \($0). Loads with the next game" } ?? "Loads with the next game"
        }
    }
    private func row(_ mod:Mod) -> some View {
        let bad = store.mods.lacksHost(mod) || (mod.enabled && mod.last == .failed)
        return VStack(spacing:0) {
            HStack(spacing:14) {
                Image(systemName:bad ? "exclamationmark.triangle.fill":"puzzlepiece.extension.fill").font(.system(size:16,weight:.semibold)).foregroundStyle(bad ? Color.orange:Color.accentBlue).frame(width:22)
                VStack(alignment:.leading,spacing:3) {
                    // The mod's own name is never translated.
                    Text(verbatim:mod.name).font(.system(size:14,weight:.medium)).lineLimit(1)
                    Text(tr:detail(mod)).font(.system(size:12)).foregroundStyle(Color.soft).lineLimit(2)
                }
                Spacer(minLength:12)
                HStack(spacing:8) {
                    if !mod.settings.isEmpty { Button(tr("Settings")) { store.openModSettings(mod) }.help(tr("Opens the mod's own settings file.")) }
                    Button(tr("Remove")) { store.removeMod(mod) }.disabled(store.locked)
                    Toggle(isOn:Binding(get:{ mod.enabled },set:{ store.setMod(mod,$0) })) { Text(verbatim:mod.name) }.toggleStyle(.switch).labelsHidden().disabled(store.locked).padding(.leading,6)
                }.glassButton().fixedSize()
            }.padding(.vertical,10).frame(minHeight:58)
        }.containerValue(\.isLine,true)
    }
    private var empty:some View {
        let shape = RoundedRectangle(cornerRadius:20,style:.continuous)
        return VStack(spacing:10) {
            Image(systemName:"puzzlepiece.extension").font(.system(size:34,weight:.medium)).foregroundStyle(Color.accentBlue)
            Text(tr:"Drop a mod here").font(.system(size:17,weight:.semibold))
            Text(tr:"A .zip, .7z or .rar as you downloaded it, a folder, or a .dll or .asi file.").font(.system(size:13)).foregroundStyle(Color.soft).multilineTextAlignment(.center)
            Button(tr("Add a Mod…")) { store.pickMod() }.glassButton(blue:true).disabled(store.locked || !store.modernEngine).padding(.top,6)
        }.frame(maxWidth:.infinity,minHeight:230).padding(20)
            .background(Color.paper.opacity(over ? 0.10:0.04),in:shape)
            .overlay { shape.strokeBorder(over ? Color.accentBlue:Color.paper.opacity(0.18),style:StrokeStyle(lineWidth:1.5,dash:[7,6])) }
            .padding(.top,22)
    }
    var body:some View {
        PageView(title:"Mods",detail:"Silvex loads them when the game starts. Your game's files are never changed.",sticker:.puzzle) {
            if !store.mods.mods.isEmpty {
                Text(tr:"Use mods").font(.system(size:13)).foregroundStyle(Color.soft)
                Toggle(tr("Use mods"),isOn:Binding(get:{ store.mods.isOn },set:{ store.setMods($0) })).toggleStyle(.switch).labelsHidden().disabled(store.locked)
                Button(tr("Add a Mod…")) { store.pickMod() }.glassButton(blue:true).disabled(store.locked || !store.modernEngine).padding(.leading,8)
            }
        } content: {
            if !store.modernEngine { Note("Mods need the engine that comes with Silvex. Install it in Setup.") }
            if store.mods.mods.isEmpty { empty } else {
                Heading("Your mods","puzzlepiece.extension.fill")
                ForEach(store.mods.mods) { row($0).opacity(store.mods.isOn ? 1:0.5) }
                if store.mods.hasHost {
                    Row(title:"ViceHook \(store.mods.hostVersion ?? "")",detail:"Loads by itself when a mod needs it. The newest one you added is kept.") { EmptyView() }
                }
                if !store.modNote.isEmpty { Text(tr:store.modNote).font(.system(size:13,weight:.medium)).padding(.top,14) }
                HStack(spacing:10) {
                    Button(tr("Show in Finder")) { store.showMods() }
                    Button(tr(store.modUpdates.isEmpty ? "Check for Newer Files" : "Refresh All (\(store.modUpdates.count))")) { if store.modUpdates.isEmpty { store.checkMods() } else { store.refreshMods() } }
                        .disabled(store.locked).help(tr("Mods you added from a folder or a file are read there again. Put a newer version in the same place, then refresh."))
                }.glassButton().padding(.top,16)
            }
            Heading("What works","checkmark.seal.fill")
            Note("Plugins that change how the game plays: .dll and .asi files, also ones made for ViceHook. The game has to be the version the mod was made for.")
            Note("What does not: mods that replace files inside the game (.rpf), and ones for Windows graphics such as ReShade.")
            Note("A mod is a program. It can read the files on your Mac and use the internet, so add only mods you trust. Back up your saves first, and turn mods off if the game stops.")
        }
        .onAppear { store.checkMods() }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in store.checkMods() }
        .dropDestination(for:URL.self) { urls,_ in store.addMods(urls); return !urls.isEmpty } isTargeted: { over = $0 }
    }
}
