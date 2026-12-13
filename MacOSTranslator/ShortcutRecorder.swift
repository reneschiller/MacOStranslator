import Foundation
import AppKit

/// Captures the next Command-based key press, used by the Preferences window
/// to record a new trigger chord. Local monitor, so it only works while the
/// Preferences window is active — which is exactly the recording flow.
///
/// Kept in its own file (and compiled into the test target) so the delivery
/// logic is unit-testable without installing a real event monitor.
@MainActor
final class ShortcutRecorder: ObservableObject {
    @Published private(set) var isRecording = false
    private var localMonitor: Any?
    /// Internal (not private) so the unit tests can observe deliveries.
    var onCapture: ((ShortcutChord) -> Void)?

    /// Starts recording; `onCapture` fires once with the recorded chord.
    /// Only Command-based chords are accepted (a plain key press is passed
    /// through untouched). Escape cancels the recording.
    func start(onCapture: @escaping (ShortcutChord) -> Void) {
        guard !isRecording else { return }
        self.onCapture = onCapture
        isRecording = true
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecording else { return event }
            if event.keyCode == ShortcutChord.escapeKeyCode { // Escape cancels
                self.stop()
                return nil
            }
            // Use the event's real character on the current keyboard layout
            // (not the hardware key code), so e.g. Y stays Y on German QWERTZ.
            if let chord = ShortcutChord(recordedCharacter: event.charactersIgnoringModifiers,
                                         keyCode: event.keyCode,
                                         modifierFlags: event.modifierFlags.rawValue) {
                self.accept(chord)
                return nil // swallow the recorded key so it does not type anywhere
            }
            return event // no Command held: not a chord, let it through
        }
    }

    /// Delivers a recorded chord to the callback exactly once, then stops
    /// recording. The callback is read BEFORE `stop()` clears it — clearing it
    /// first was the M4 bug that made recorded chords never apply.
    func accept(_ chord: ShortcutChord) {
        let callback = onCapture
        stop()
        callback?(chord)
    }

    func stop() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
        }
        localMonitor = nil
        isRecording = false
        onCapture = nil
    }
}
