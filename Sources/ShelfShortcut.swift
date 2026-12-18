import AppKit
import Carbon.HIToolbox

enum ShelfShortcut: String, CaseIterable {
    case controlOptionV
    case controlOptionS
    case controlShiftV
    case controlOptionCommandV
    case off

    var label: String {
        switch self {
        case .controlOptionV: return "⌃⌥V"
        case .controlOptionS: return "⌃⌥S"
        case .controlShiftV: return "⌃⇧V"
        case .controlOptionCommandV: return "⌃⌥⌘V"
        case .off: return "Off"
        }
    }

    var spokenName: String {
        switch self {
        case .controlOptionV: return "Control Option V"
        case .controlOptionS: return "Control Option S"
        case .controlShiftV: return "Control Shift V"
        case .controlOptionCommandV: return "Control Option Command V"
        case .off: return "Off"
        }
    }

    var character: String {
        switch self {
        case .controlOptionS: return "s"
        case .off: return ""
        default: return "v"
        }
    }

    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .controlOptionV, .controlOptionS: return [.control, .option]
        case .controlShiftV: return [.control, .shift]
        case .controlOptionCommandV: return [.control, .option, .command]
        case .off: return []
        }
    }

    var binding: (code: UInt32, modifiers: UInt32)? {
        guard self != .off else { return nil }
        var flags: UInt32 = 0
        if modifiers.contains(.control) { flags |= UInt32(controlKey) }
        if modifiers.contains(.option) { flags |= UInt32(optionKey) }
        if modifiers.contains(.command) { flags |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { flags |= UInt32(shiftKey) }
        return (UInt32(character == "s" ? kVK_ANSI_S : kVK_ANSI_V), flags)
    }

    @MainActor func display(on item: NSMenuItem) {
        item.keyEquivalent = character
        item.keyEquivalentModifierMask = modifiers
    }
}

// Register only the chosen combination with macOS. This uses the application
// event target on the main thread and never needs a keyboard event monitor.
final class ShelfHotKey {
    private static let signature: OSType = 0x43536866 // CShf
    private var handler: EventHandlerRef?
    private var registration: EventHotKeyRef?
    private var sequence: UInt32 = 0
    private(set) var current: ShelfShortcut = .off
    var onPress: () -> Void = {}

    private func installHandler() -> Bool {
        if handler != nil { return true }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event = event, let context = context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<ShelfHotKey>.fromOpaque(context).takeUnretainedValue()
            return owner.handle(event)
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        return status == noErr && handler != nil
    }

    func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        let result = GetEventParameter(event, EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        guard result == noErr, registration != nil, id.signature == Self.signature,
              id.id == sequence else { return OSStatus(eventNotHandledErr) }
        onPress()
        return noErr
    }

    @discardableResult
    func set(_ shortcut: ShelfShortcut) -> Bool {
        guard let binding = shortcut.binding else {
            stop()
            return true
        }
        if current == shortcut { return true }
        guard installHandler() else { return false }
        let id = EventHotKeyID(signature: Self.signature, id: sequence &+ 1)
        var next: EventHotKeyRef?
        // Acquire the new combination first. A conflict keeps the old one active.
        let status = RegisterEventHotKey(binding.code, binding.modifiers, id,
            GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &next)
        guard status == noErr, let next = next else { return false }
        if let old = registration { UnregisterEventHotKey(old) }
        registration = next
        sequence = id.id
        current = shortcut
        return true
    }

    func stop() {
        if let old = registration { UnregisterEventHotKey(old) }
        if let installed = handler { RemoveEventHandler(installed) }
        registration = nil
        handler = nil
        current = .off
    }

    deinit { stop() }
}
