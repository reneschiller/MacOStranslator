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
/// The key is stored as the **character the user actually typed on their
/// keyboard layout** (e.g. "Y" stays "Y" on a German QWERTZ keyboard), not as
/// the layout-independent hardware key code — that was the M4 layout bug.
/// Both the recorder and the global event tap produce this same character
/// representation, so matching is consistent. Pure value type, no
/// AppKit/CoreGraphics dependencies, compiled into the test target.
struct ShortcutChord: Equatable, Sendable {
    /// The key as an uppercased character produced on the current keyboard
    /// layout (e.g. "C", "Y", "1"), or a fallback label like "Key 99" for
    /// special keys that produce no printable character.
    let key: String
    /// Bitmask of `ModifierFlag` raw values, e.g. command = 0x100000.
    let modifiers: UInt

    init(key: String, modifiers: UInt) {
        self.key = key
        self.modifiers = modifiers
    }

    /// The default trigger: double Command+C (like DeepL).
    static let `default` = ShortcutChord(key: "C", modifiers: ModifierFlag.command.rawValue)

    /// Carbon key code of the Escape key (cancels shortcut recording).
    static let escapeKeyCode: UInt16 = 0x35

    /// Builds a chord from a raw key press, as captured by the shortcut
    /// recorder: `characters` is the event's real character on the current
    /// layout (`NSEvent.charactersIgnoringModifiers`), `keyCode` the hardware
    /// code (used for the Escape check and as a fallback label).
    /// Returns nil when the press is not a recordable chord: Escape, or any
    /// press without the Command key. Only the four modifier keys are kept.
    init?(recordedCharacter characters: String?, keyCode: UInt16, modifierFlags: UInt) {
        guard keyCode != ShortcutChord.escapeKeyCode else { return nil }
        let relevant = ModifierFlag.command.rawValue
            | ModifierFlag.option.rawValue
            | ModifierFlag.control.rawValue
            | ModifierFlag.shift.rawValue
        let mods = modifierFlags & relevant
        guard mods & ModifierFlag.command.rawValue != 0 else { return nil }
        self.init(key: ShortcutChord.normalizeKey(characters ?? "", keyCode: keyCode), modifiers: mods)
    }

    /// True when the chord cuts the selection when its first press passes
    /// through (Command+X). Such chords are allowed, but the Preferences UI
    /// must warn before saving them (SPEC.md section 3, decision 6).
    var isDestructive: Bool {
        modifiers & ModifierFlag.command.rawValue != 0 && key == "X"
    }

    /// True when a key press belongs to this chord: the key character matches
    /// (case-insensitively, so both sides can pass any casing) and every
    /// required modifier is held (extra modifiers are ignored, so e.g.
    /// Cmd+Shift+C still matches a plain Cmd+C chord).
    func matches(key: String, modifiers: UInt) -> Bool {
        self.key == key.uppercased() && (modifiers & self.modifiers) == self.modifiers
    }

    /// Human-readable form, e.g. "⌘C" or "⇧⌘S".
    var displayString: String {
        var parts: [String] = []
        if modifiers & ModifierFlag.control.rawValue != 0 { parts.append("⌃") }
        if modifiers & ModifierFlag.option.rawValue != 0 { parts.append("⌥") }
        if modifiers & ModifierFlag.shift.rawValue != 0 { parts.append("⇧") }
        if modifiers & ModifierFlag.command.rawValue != 0 { parts.append("⌘") }
        parts.append(key)
        return parts.joined()
    }

    /// Normalizes a produced character into a chord key: the uppercased
    /// character itself, unless it is a special (private-use, e.g. function
    /// key) character — then a sensible label from the hardware key code.
    static func normalizeKey(_ characters: String, keyCode: UInt16) -> String {
        if let first = characters.first, !isSpecialKeyCharacter(first) {
            return String(first).uppercased()
        }
        return keyNames[keyCode] ?? "Key \(keyCode)"
    }

    /// Private-use Unicode range used by macOS for function/special keys.
    private static func isSpecialKeyCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { $0.value >= 0xF700 && $0.value <= 0xF8FF }
    }

    /// Hardware key code → US-layout character. Only used to migrate old
    /// keyCode-based preferences and as a last-resort fallback label — never
    /// for matching.
    static let keyNames: [UInt16: String] = [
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
