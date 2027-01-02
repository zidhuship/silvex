// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

struct ControlsPage: View {
    @ObservedObject var store: Store
    @StateObject private var monitor = PadMonitor()
    @LocalState private var side = ControlsSide()
    @LocalState private var mapping = false
    @LocalState private var own = [String:String]()
    @LocalState private var editing = false
    private var letters:String { store.modernEngine ? (store.library.input.layout ?? .automatic).letters : KeyLayout.us }
    private func keep(_ next:[String:String]) {
        do { try OwnKeys.save(next); own = next } catch { store.problem = "Your keys could not be saved. \(error.localizedDescription)" }
    }
    /// Nil is Custom. A ready-made layout puts the player's own keys aside, and Custom brings them back.
    private var choice:Binding<KeyLayout?> {
        Binding(get:{ own.isEmpty ? store.library.input.layout ?? .automatic : nil },set:{ next in
            if let next {
                if !own.isEmpty { store.library.input.ownKeys = own; keep([:]) }
                store.library.input.layout = next == .automatic ? nil : next
            } else {
                if own.isEmpty, let aside = store.library.input.ownKeys { keep(aside) }
                editing = true
            }
        })
    }
    private func caps(_ ids:String...) -> String {
        let names = ids.compactMap { OwnKeys.main(OwnKeys.keys($0,own,on:letters)).map(OwnKeys.name) }
        return names.joined(separator:names.allSatisfy { $0.count == 1 } ? " " : ", ")
    }
    private let pulse = Timer.publish(every:0.1,on:.main,in:.common).autoconnect()
    private func look() {
        if NSApp.isActive && !store.locked { monitor.scan() }
        // Not while buttons are being mapped: a short dropout would close that panel.
        guard !mapping else { return }
        var next = side
        next.see(monitor.connected.count)
        if next != side { side = next }
    }
    private func keys(_ title:String,_ items:[(String,String)]) -> some View {
        VStack(alignment:.leading,spacing:8) {
            Text(tr:title).font(.system(size:17,weight:.semibold)).padding(.bottom,3)
            ForEach(items.indices,id:\.self) { i in
                HStack {
                    Text(tr:items[i].0).foregroundStyle(Color.soft).lineLimit(1)
                    Spacer(minLength:6)
                    if items[i].1.contains("click") || items[i].1 == "Mouse" || items[i].1.contains("on,") || items[i].1 == "Arrow keys" { Text(tr:items[i].1).fontWeight(.medium) } else { Keycaps(items[i].1) }
                }.font(.system(size:13))
            }
        }.frame(maxWidth:.infinity)
    }
    var body: some View {
        PageView(title:"Controls",detail:store.modernEngine ? "Esc shows the mouse, a click goes back to the game. Fn F10 opens the in-game settings." : "Fn F8 frees the pointer. Fn F10 opens the in-game settings.",sticker:.pad) {
            GlassPicker(Binding(get:{ side.controller },set:{ side.pick($0) }),[(true,"Controller"),(false,"Keyboard and Mouse")])
        } content: {
            if side.controller { ControllerPanel(store:store,monitor:monitor,showingMap:$mapping) } else {
                if store.modernEngine {
                    HStack(alignment:.top,spacing:34) {
                        keys("On foot",[("Move",caps("move_up","move_left","move_down","move_right")),("Sprint, jump",caps("crouch","sprint")),("Crouch, cover",caps("reload","cover")),("Aim, fire",caps("aim_key","shoot_key") == "Right click, Left click" ? "Right, left click" : caps("aim_key","shoot_key")),("Interact",caps("interact")),("Weapon wheel",caps("weapon_wheel"))])
                        keys("Driving",[("Get in or out",caps("enter_vehicle")),("Gas",caps("move_up")),("Brake, reverse",caps("move_down")),("Steer",caps("move_left","move_right")),("Handbrake",caps("handbrake")),("Horn, radio",caps("horn","radio_wheel"))])
                        keys("Phone and menus",[("Move, phone",caps("dpad_up","dpad_down","dpad_left","dpad_right") == "↑ ↓ ← →" ? "Arrow keys" : caps("dpad_up","dpad_down","dpad_left","dpad_right")),("Accept",caps("confirm")),("Back",caps("cancel")),("Pause, view",caps("menu","view")),("Change keys","Fn F10")])
                    }.padding(.top,22)
                } else {
                    HStack(alignment:.top,spacing:34) {
                        keys("On foot",[("Move","W A S D"),("Sprint, jump","Shift, Space"),("Look","Mouse"),("Aim","Right click"),("Fire","Left click"),("Weapon wheel","Tab")])
                        keys("Driving",[("Get in or out","F"),("Gas","W"),("Brake, reverse","S"),("Steer","A, D"),("Horn","E"),("Driving keys","H on, G switch")])
                        keys("Button prompts",[("A, B","Return, B"),("X, Y","X, Y"),("LT, RT","U, O"),("LB, RB","Tab, Q"),("D-pad","Arrow keys"),("View, Menu","V, Esc")])
                    }.padding(.top,22)
                }
                if store.modernEngine {
                    Heading("Keyboard","keyboard.fill")
                    Row(title:"Keyboard layout",detail:"Automatic follows your Mac. The keys keep their place.") {
                        GlassPicker(choices:KeyLayout.allCases.map { ($0 as KeyLayout?,$0.name) } + [(nil,"Custom")],selected:Binding<KeyLayout??>(get:{ .some(choice.wrappedValue) },set:{ if let next = $0 { choice.wrappedValue = next } }))
                    }.disabled(store.locked)
                    Row(title:"Your own keys",detail:"Set the key for any action. Changes from the game show here too.") {
                        Button(tr("Change Keys…")) { choice.wrappedValue = nil }.glassButton()
                    }.disabled(store.locked)
                }
                Heading("Mouse and steering","computermouse.fill")
                Group {
                    Row(title:"Mouse input") { Toggle(tr("Mouse input"),isOn:$store.library.options.mouse).toggleStyle(.switch) }
                    Row(title:"Mouse sensitivity") {
                        Slider(value:$store.library.options.sensitivity,in:0.25...3).frame(width:240)
                        Text(tr:String(format:"%.2f×",store.library.options.sensitivity)).font(.system(size:13)).monospacedDigit().foregroundStyle(Color.soft).frame(width:44,alignment:.trailing)
                    }.disabled(!store.library.options.mouse)
                    Row(title:"Smooth steering") { Toggle(tr("Smooth steering"),isOn:$store.library.options.smoothing).toggleStyle(.switch) }
                    if store.modernEngine {
                        Row(title:"Look around with I J K L",detail:store.looksBesideMouse ? "The keys move the camera as the right stick does, beside the mouse, on foot and in cars" : "The keys move the camera as the right stick does, beside the mouse. Planes then fly with I K and J L, not the mouse") {
                            Toggle(tr("Look around with I J K L"),isOn:Binding(get:{store.library.input.lookKeys == true},set:{store.library.input.lookKeys = $0 ? true : nil})).toggleStyle(.switch)
                        }.onAppear { store.lookAtEngine() }
                    }
                    Button(tr("Reset Mouse and Steering")) {
                        store.library.options.sensitivity = 1; store.library.options.smoothing = true; store.library.options.mouse = true
                    }.glassButton().padding(.top,12)
                }.disabled(store.locked)
                Note(store.modernEngine ? "Keys you change in the game are kept for the next start." : store.enhanced && store.library.input.keys != InputSettings.keyboard ? "These are the default keys. Controller, Remap shows yours."
                     : "If W walks when you want to drive, tap G.")
            }
        }.sheet(isPresented:$editing) { OwnKeysPanel(own:Binding(get:{ own },set:{ keep($0) }),letters:letters) }
            .onAppear { monitor.scan(); side.open(monitor.connected.count); own = OwnKeys.load() }.onChange(of:store.locked) { own = OwnKeys.load() }.onReceive(pulse) { _ in look() }
    }
}
