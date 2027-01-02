// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import Carbon

/// Option-Command-S while a game runs, wherever the keyboard is: in the game, which cannot be asked, and in Silvex while
/// the game is suspended. A hot key of macOS, so it needs no permission, and the game does not get the key. Without a
/// game the key is every other app's again.
final class SuspendKey {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let pressed: () -> Void
    init(_ pressed: @escaping () -> Void) {
        self.pressed = pressed
        var kind = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(),{ _,event,me in
            var id = EventHotKeyID()
            GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),nil,MemoryLayout<EventHotKeyID>.size,nil,&id)
            guard id.signature == SuspendKey.signature, let me else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<SuspendKey>.fromOpaque(me).takeUnretainedValue()
            DispatchQueue.main.async { key.pressed() }
            return noErr
        },1,&kind,Unmanaged.passUnretained(self).toOpaque(),&handler)
    }
    func listen(_ on: Bool) {
        if on, key == nil {
            // Taken by another app already: the button and the menu still do it.
            RegisterEventHotKey(UInt32(kVK_ANSI_S),UInt32(cmdKey | optionKey),EventHotKeyID(signature:Self.signature,id:1),GetEventDispatcherTarget(),0,&key)
        } else if !on, let taken = key {
            UnregisterEventHotKey(taken)
            key = nil
        }
    }
    deinit {
        listen(false)
        if let handler { RemoveEventHandler(handler) }
    }
    /// 'SXSK'
    private static let signature: OSType = 0x5358_534B
}
