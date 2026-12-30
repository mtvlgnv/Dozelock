import AppKit
import Carbon.HIToolbox

/// A key with the modifiers held down, the way Carbon counts them.
struct Shortcut: Codable, Equatable {
    var key: UInt32
    var modifiers: UInt32

    static let standard = Shortcut(key: UInt32(kVK_ANSI_K), modifiers: UInt32(controlKey | optionKey))
    private static let setting = "shortcut"

    static var saved: Shortcut {
        get { UserDefaults.standard.data(forKey: setting).flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: setting) }
    }

    init(key: UInt32, modifiers: UInt32) {
        self.key = key
        self.modifiers = modifiers
    }

    init(_ event: NSEvent) {
        self.init(key: UInt32(event.keyCode), modifiers: Self.carbon(event.modifierFlags))
    }

    static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var out = 0
        if flags.contains(.control) { out |= controlKey }
        if flags.contains(.option) { out |= optionKey }
        if flags.contains(.shift) { out |= shiftKey }
        if flags.contains(.command) { out |= cmdKey }
        return UInt32(out)
    }

    static func symbols(_ modifiers: UInt32) -> String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined()
    }

    var label: String { Self.symbols(modifiers) + Self.name(of: key) }

    /// Without ⌃ or ⌘ it would take a key away from ordinary typing.
    var isSafe: Bool { modifiers & UInt32(controlKey | cmdKey) != 0 }

    /// True when macOS itself already uses it, for example for Spotlight.
    var isTakenBySystem: Bool {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let keys = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        return keys.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true
                && ($0[kHISymbolicHotKeyCode as String] as? UInt32) == key
                && ($0[kHISymbolicHotKeyModifiers as String] as? UInt32) == modifiers
        }
    }

    private static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15",
    ]

    /// What is printed on the key in the keyboard layout in use, in Latin letters.
    private static func name(of key: UInt32) -> String {
        if let name = named[Int(key)] { return name }
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let layout = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = layout.withUnsafeBytes {
            UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress, UInt16(key), UInt16(kUCKeyActionDisplay), 0,
                           UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &length, &characters)
        }
        guard status == noErr, length > 0 else { return "?" }
        return String(utf16CodeUnits: characters, count: length).uppercased()
    }
}

/// Opens the panel from any app. Carbon hot keys need no Accessibility permission.
enum HotKey {
    nonisolated(unsafe) private static var action: () -> Void = {}
    nonisolated(unsafe) private static var reference: EventHotKeyRef?
    nonisolated(unsafe) private static var isListening = false

    @discardableResult
    static func register(_ shortcut: Shortcut, _ action: @escaping () -> Void) -> Bool {
        pause()
        self.action = action
        if !isListening {
            var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetEventDispatcherTarget(), { _, _, _ in
                HotKey.action()
                return noErr
            }, 1, &pressed, nil, nil)
            isListening = true
        }
        return RegisterEventHotKey(shortcut.key, shortcut.modifiers, EventHotKeyID(signature: 0x444F_5A45, id: 1),
                                   GetEventDispatcherTarget(), 0, &reference) == noErr
    }

    /// So the keys reach the panel while a new shortcut is being chosen.
    static func pause() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }
}
