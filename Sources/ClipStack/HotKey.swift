import Carbon.HIToolbox

/// Global keyboard shortcut via Carbon's RegisterEventHotKey.
/// Works system-wide and needs no special permission.
final class HotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &eventType, userData, &handlerRef)

        let id = EventHotKeyID(signature: OSType(0x434C_5053), id: 1) // "CLPS"
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            NSLog("ClipStack: could not register hotkey (status \(status)); it may be used by another app.")
        }
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}

enum Shortcut: String, CaseIterable {
    case shiftCmdV, ctrlCmdV, optCmdV, ctrlOptCmdV

    var keyCode: UInt32 { UInt32(kVK_ANSI_V) }

    var modifiers: UInt32 {
        switch self {
        case .shiftCmdV: return UInt32(cmdKey | shiftKey)
        case .ctrlCmdV: return UInt32(cmdKey | controlKey)
        case .optCmdV: return UInt32(cmdKey | optionKey)
        case .ctrlOptCmdV: return UInt32(cmdKey | optionKey | controlKey)
        }
    }

    var title: String {
        switch self {
        case .shiftCmdV: return "⇧⌘V"
        case .ctrlCmdV: return "⌃⌘V"
        case .optCmdV: return "⌥⌘V"
        case .ctrlOptCmdV: return "⌃⌥⌘V"
        }
    }
}
