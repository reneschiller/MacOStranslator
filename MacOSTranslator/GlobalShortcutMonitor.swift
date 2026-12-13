import Foundation
import AppKit
import CoreGraphics
import ApplicationServices
import Carbon.HIToolbox
// ShortcutRecorder lives in ShortcutRecorder.swift (also compiled into the test target).

/// Translates a hardware key code into the character it produces on the
/// *current* keyboard layout (e.g. key code 0x06 is "Z" on US but "Y" on
/// German QWERTZ). Used by the global event tap so matching compares the same
/// layout-correct character that the shortcut recorder records. App-target
/// only — this touches the real keyboard layout and is not unit-tested.
enum KeyboardCharacterTranslator {
    /// The unmodified character produced by `keyCode` on the current layout.
    static func character(forKeyCode keyCode: UInt16) -> String? {
        guard let sourceUnmanaged = TISCopyCurrentKeyboardLayoutInputSource() else { return nil }
        let source = sourceUnmanaged.takeUnretainedValue()
        guard let layoutProperty = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return nil
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(layoutProperty).takeUnretainedValue() as Data
        var deadKeyState = UInt32(0)
        var characters = [UniChar](repeating: 0, count: 8)
        var actualLength = 0
        let status = layoutData.withUnsafeBytes { rawBytes in
            // Modifier state 0: the unmodified character, matching what
            // NSEvent.charactersIgnoringModifiers reports in the recorder.
            UCKeyTranslate(
                rawBytes.bindMemory(to: UCKeyboardLayout.self).baseAddress,
                keyCode,
                0, // kUCKeyActionDown
                0,
                UInt32(LMGetKbdType()),
                UInt32(kUCKeyTranslateNoDeadKeysMask),
                &deadKeyState,
                characters.count,
                &actualLength,
                &characters
            )
        }
        guard status == noErr, actualLength > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: actualLength)
    }
}

/// Thin wrapper over macOS Accessibility trust (the permission the global
/// keyboard hook needs). Kept separate so the rest of the app never touches
/// the AX API directly.
enum AccessibilityTrust {
    /// True when the app is allowed to observe/control input system-wide.
    /// With `prompt: true` the system shows its own permission dialog.
    static func isTrusted(prompt: Bool = false) -> Bool {
        // "AXTrustedCheckOptionPrompt" is the value of the kAXTrustedCheckOptionPrompt
        // constant; using the literal avoids the Swift 6 concurrency error on the global var.
        let options = ["AXTrustedCheckOptionPrompt": prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// System Settings › Privacy & Security › Accessibility.
    static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// The global keyboard trigger behind the app (M4): watches key presses
/// system-wide and fires `onTrigger` on a double-press of the recorded chord.
/// The real implementation is `CGEventTapShortcutMonitor`; tests exercise the
/// `DoublePressDetector` state machine directly instead.
protocol GlobalShortcutMonitoring: AnyObject {
    var onTrigger: (@Sendable () -> Void)? { get set }
    var isRunning: Bool { get }
    func start()
    func stop()
    /// Picks up a newly recorded chord.
    func setChord(_ chord: ShortcutChord)
}

/// Watches key-down events system-wide via a `CGEventTap` and feeds them to a
/// `DoublePressDetector`. The first press of the chord always passes through;
/// the second press within 500 ms is swallowed (the tap returns nil for it)
/// and fires the trigger.
///
/// Requires the Accessibility permission; `start()` does nothing until
/// `AccessibilityTrust.isTrusted()` is true. All public methods are meant to be
/// called on the main thread.
final class CGEventTapShortcutMonitor: GlobalShortcutMonitoring {
    private let lock = NSLock()
    private var _onTrigger: (@Sendable () -> Void)?
    var onTrigger: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onTrigger }
        set { lock.lock(); _onTrigger = newValue; lock.unlock() }
    }
    /// Fires when the first press of the chord passes through (M5: that press
    /// performs the user's copy, so it is the baseline for clipboard capture).
    private var _onFirstPress: (@Sendable () -> Void)?
    var onFirstPress: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return _onFirstPress }
        set { lock.lock(); _onFirstPress = newValue; lock.unlock() }
    }

    private(set) var isRunning = false
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let detector: DoublePressDetector

    init(chord: ShortcutChord, window: TimeInterval = 0.5) {
        self.detector = DoublePressDetector(chord: chord, window: window)
    }

    func setChord(_ chord: ShortcutChord) {
        detector.setChord(chord)
    }

    /// Installs the event tap. No-op if already running or if the Accessibility
    /// permission is missing (an event tap cannot be created without it).
    func start() {
        guard !isRunning, AccessibilityTrust.isTrusted() else { return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap, // active tap: returning nil from the callback swallows the event
            eventsOfInterest: mask,
            callback: Self.tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return
        }
        tap = newTap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        runLoopSource = source
        isRunning = true
    }

    func stop() {
        if let tap { CFMachPortInvalidate(tap) }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        isRunning = false
        detector.reset()
    }

    deinit {
        stop()
    }

    /// Called from the event-tap callback for every key-down event.
    /// `key` is the layout-correct character of the pressed key. Internal so
    /// the unit tests can drive the same path the tap callback uses.
    /// Returns the decision for that event.
    func handleKeyPress(key: String, modifiers: UInt, timestamp: TimeInterval) -> DoublePressDetector.Decision {
        let press = KeyPress(key: key, modifiers: modifiers, timestamp: timestamp)
        let decision = detector.process(press)
        // A chord press that passes through is the first press of a pair: the
        // user's own copy/cut happens with it, so notify the M5 baseline hook.
        if decision == .passThrough && detector.matches(press) {
            let firstPress = onFirstPress
            DispatchQueue.main.async { firstPress?() }
        }
        if case .swallowAndTrigger = decision {
            let callback = onTrigger
            DispatchQueue.main.async { callback?() }
        }
        return decision
    }

    /// The C callback for the event tap. Runs on the main run loop (the loop
    /// the source was added to). Returning nil deletes the event — that is how
    /// the second press of the chord is swallowed.
    private static let tapCallback: CGEventTapCallBack = { _, type, event, refcon in
        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }
        // Ignore auto-repeat (holding the key down must not count as presses).
        guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else {
            return Unmanaged.passUnretained(event)
        }
        let monitor = Unmanaged<CGEventTapShortcutMonitor>.fromOpaque(refcon!).takeUnretainedValue()
        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
        let deviceIndependent: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        let modifiers = UInt(event.flags.intersection(deviceIndependent).rawValue)
        // Layout-correct character of the pressed key (QWERTZ-safe); fall back
        // to the hardware-code label if translation fails.
        let character = KeyboardCharacterTranslator.character(forKeyCode: keyCode) ?? ""
        let key = ShortcutChord.normalizeKey(character, keyCode: keyCode)
        let decision = monitor.handleKeyPress(
            key: key,
            modifiers: modifiers,
            timestamp: CFAbsoluteTimeGetCurrent()
        )
        switch decision {
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .swallowAndTrigger:
            return nil // swallow the second press
        }
    }
}
