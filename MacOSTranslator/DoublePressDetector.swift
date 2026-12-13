import Foundation

/// One key-down event fed into the double-press detector.
///
/// `key` is the character the key produces on the current keyboard layout
/// (already normalized by the producer), so matching is layout-correct.
/// The timestamp is injectable so the unit tests can simulate presses at
/// exact points in time instead of relying on the wall clock.
struct KeyPress: Sendable {
    let key: String
    let modifiers: UInt
    let timestamp: TimeInterval
}

/// The double-press state machine behind the global shortcut (M4).
///
/// Rules (SPEC.md section 3, Flow A):
/// - The first press of the recorded chord always passes through (the user's
///   normal copy/cut still works).
/// - A second press of the same chord within the window (500 ms) is swallowed
///   and fires the trigger.
/// - A press outside the window starts a new pair: it passes through.
/// - Key presses that do not match the chord always pass through and do not
///   affect the timing state.
/// - After a trigger fires, the next matching press starts a fresh pair.
///
/// Pure Foundation (no CoreGraphics), thread-safe, and compiled into the
/// test target so the timing logic is unit-tested directly.
final class DoublePressDetector: @unchecked Sendable {

    /// What the monitor should do with the event that was just processed.
    enum Decision: Equatable {
        /// Let the event through to the system (normal behavior).
        case passThrough
        /// Swallow the event and fire the trigger.
        case swallowAndTrigger
    }

    /// The double-press window in seconds (two presses within this time
    /// count as one trigger). Default: 500 ms, like DeepL.
    let window: TimeInterval

    private var chord: ShortcutChord
    private var lastMatchingPress: TimeInterval?
    private let lock = NSLock()

    init(chord: ShortcutChord, window: TimeInterval = 0.5) {
        self.chord = chord
        self.window = window
    }

    /// Updates the chord (e.g. when the user records a new shortcut in Preferences).
    func setChord(_ newChord: ShortcutChord) {
        lock.lock(); chord = newChord; lock.unlock()
    }

    /// Processes one key press and decides what to do with it.
    func process(_ press: KeyPress) -> Decision {
        lock.lock()
        defer { lock.unlock() }
        guard chord.matches(key: press.key, modifiers: press.modifiers) else {
            return .passThrough
        }
        if let last = lastMatchingPress, press.timestamp - last <= window {
            // Second press inside the window: swallow it, fire the trigger,
            // and reset so the next press starts a fresh pair.
            lastMatchingPress = nil
            return .swallowAndTrigger
        }
        lastMatchingPress = press.timestamp
        return .passThrough
    }

    /// True when `press` matches the current chord, regardless of timing.
    /// Used by the monitor to tell a chord's first press (which passes through
    /// and performs the user's copy) apart from unrelated keys — that is when
    /// the clipboard baseline for M5 capture is noted.
    func matches(_ press: KeyPress) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return chord.matches(key: press.key, modifiers: press.modifiers)
    }

    /// Forgets any pending first press (e.g. when the monitor stops).
    func reset() {
        lock.lock(); lastMatchingPress = nil; lock.unlock()
    }
}
