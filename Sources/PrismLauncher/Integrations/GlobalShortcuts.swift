import AppKit
import Carbon.HIToolbox

@MainActor
final class GlobalShortcuts {
    private let signature: OSType = 0x50524D4C
    private var eventHandler: EventHandlerRef?
    private var registrations = [UInt32: EventHotKeyRef]()
    var onPress: (() -> Void)?

    func register(_ shortcut: Shortcut, slot: UInt32) -> OSStatus {
        if let status = startHandler(), status != noErr { return status }
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                                         EventHotKeyID(signature: signature, id: slot),
                                         GetApplicationEventTarget(), 0, &reference)
        if let reference, status == noErr { registrations[slot] = reference }
        return status
    }

    func unregister() {
        for reference in registrations.values { UnregisterEventHotKey(reference) }
        registrations.removeAll()
    }

    func stop() {
        unregister()
        if let eventHandler { RemoveEventHandler(eventHandler) }
        eventHandler = nil
    }

    private func startHandler() -> OSStatus? {
        guard eventHandler == nil else { return nil }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x50524D4C else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<GlobalShortcuts>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { owner.onPress?() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
    }
}

extension Shortcut {
    static let f4 = Shortcut(keyCode: UInt32(kVK_F4), modifiers: 0, key: "F4")
    private static let keys: [UInt16: String] = [
        36: "↩", 48: "⇥", 49: "Space", 51: "⌫", 71: "Clear", 76: "Enter",
        115: "Home", 116: "Page Up", 117: "⌦", 119: "End", 121: "Page Down",
        123: "←", 124: "→", 125: "↓", 126: "↑"
    ]
    private static let functionKeys: [UInt16: Int] = [
        122: 1, 120: 2, 99: 3, 118: 4, 96: 5, 97: 6, 98: 7, 100: 8, 101: 9, 109: 10,
        103: 11, 111: 12, 105: 13, 107: 14, 113: 15, 106: 16, 64: 17, 79: 18, 80: 19, 90: 20
    ]

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }

        let function = Self.functionKeys[event.keyCode]
        let hasModifier = carbon & UInt32(cmdKey | controlKey | optionKey) != 0
        guard function != nil || hasModifier else { return nil }
        let name = function.map { "F\($0)" }
            ?? Self.keys[event.keyCode]
            ?? event.charactersIgnoringModifiers?.uppercased()
        guard let name, !name.isEmpty,
              !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon, key: name)
    }

    var display: String {
        let flags: [(UInt32, String)] = [
            (UInt32(controlKey), "⌃"), (UInt32(optionKey), "⌥"),
            (UInt32(shiftKey), "⇧"), (UInt32(cmdKey), "⌘")
        ]
        let label = key == "Space" ? String(localized: "Space") : key
        return flags.filter { modifiers & $0.0 != 0 }.map(\.1).joined() + label
    }
}
