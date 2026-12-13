import Foundation

/// Modifier keys of a shortcut chord, as plain bit flags.
///
/// The raw values match `CGEventFlags` exactly, but are kept as plain
/// `UInt` so this model stays free of CoreGraphics and can be compiled
/// straight into the unit-test target.
enum ModifierFlag: UInt, Sendable {
    case shift = 0x20000
    case control = 0x40000
    case option = 0x80000
    case command = 0x100000
}

/// A keyboard chord (modifier(s) + one key) used as the global trigger,
/// e.g. Command+C. The trigger fires when the chord is pressed twice within
/// the double-press window (see `DoublePressDetector`).
///
/// This is a pure value type with no AppKit/CoreGraphics dependencies so the
/// unit tests can exercise it directly.
struct ShortcutChord: Equatable, Sendable {
    /// Carbon key code of the trigger key (e.g. 0x08 = ANSI C).
    let keyCode: UInt16
    /// Bitmask of `ModifierFlag` raw values, e.g. command = 0x100000.
    let modifiers: UInt

    init(keyCode: UInt16, modifiers: UInt) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// The default trigger: double Command+C (like DeepL).
    static let `default` = ShortcutChord(keyCode: KeyCode.ansiC, modifiers: ModifierFlag.command.rawValue)

    /// Carbon key code of the Escape key (cancels shortcut recording).
    static let escapeKeyCode: UInt16 = 0x35

    /// Builds a chord from a raw key-press, as captured by the shortcut
    /// recorder. Returns nil when the press is not a recordable chord:
    /// Escape (cancels recording) or any press without the Command key.
    /// Only the four modifier keys are kept; device-specific flag bits are
    /// stripped. Pure and unit-tested.
    init?(recordedKeyCode keyCode: UInt16, modifierFlags: UInt) {
        guard keyCode != ShortcutChord.escapeKeyCode else { return nil }
        let relevant = ModifierFlag.command.rawValue
            | ModifierFlag.option.rawValue
            | ModifierFlag.control.rawValue
            | ModifierFlag.shift.rawValue
        let mods = modifierFlags & relevant
        guard mods & ModifierFlag.command.rawValue != 0 else { return nil }
        self.init(keyCode: keyCode, modifiers: mods)
    }

    /// ANSI key codes (Carbon `kVK_ANSI_*`) for the keys a chord can use.
    enum KeyCode {
        static let ansiC: UInt16 = 0x08
        static let ansiX: UInt16 = 0x07
    }

    /// True when the chord cuts the selection when its first press passes
    /// through (Command+X). Such chords are allowed, but the Preferences UI
    /// must warn before saving them (SPEC.md section 3, decision 6).
    var isDestructive: Bool {
        modifiers & ModifierFlag.command.rawValue != 0 && keyCode == KeyCode.ansiX
    }

    /// True when a key press belongs to this chord: the key code matches and
    /// every required modifier is held (extra modifiers are ignored, so
    /// e.g. Cmd+Shift+C still matches a plain Cmd+C chord).
    func matches(keyCode: UInt16, modifiers: UInt) -> Bool {
        self.keyCode == keyCode && (modifiers & self.modifiers) == self.modifiers
    }

    /// Human-readable form, e.g. "⌘C" or "⇧⌘S".
    var displayString: String {
        var parts: [String] = []
        if modifiers & ModifierFlag.control.rawValue != 0 { parts.append("⌃") }
        if modifiers & ModifierFlag.option.rawValue != 0 { parts.append("⌥") }
        if modifiers & ModifierFlag.shift.rawValue != 0 { parts.append("⇧") }
        if modifiers & ModifierFlag.command.rawValue != 0 { parts.append("⌘") }
        parts.append(keyName)
        return parts.joined()
    }

    /// The key's display name, e.g. "C"; falls back to "Key <code>".
    var keyName: String {
        Self.keyNames[keyCode] ?? "Key \(keyCode)"
    }

    /// ANSI key code → character, for the keys a chord can reasonably use.
    private static let keyNames: [UInt16: String] = [
        0x00: "A", 0x01: "S", 0x02: "D", 0x03: "F", 0x04: "H", 0x05: "G",
        0x06: "Z", 0x07: "X", 0x08: "C", 0x09: "V", 0x0B: "B", 0x0C: "Q",
        0x0D: "W", 0x0E: "E", 0x0F: "R", 0x10: "Y", 0x11: "T",
        0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x16: "6", 0x17: "5",
        0x18: "=", 0x19: "9", 0x1A: "7", 0x1B: "-", 0x1C: "8", 0x1D: "0",
        0x1E: "]", 0x1F: "O", 0x20: "U", 0x21: "[", 0x22: "I", 0x23: "P",
        0x25: "L", 0x26: "J", 0x27: "'", 0x28: "K", 0x29: ";", 0x2A: "\\",
        0x2B: ",", 0x2C: "/", 0x2D: "N", 0x2E: "M", 0x2F: ".",
    ]
}
