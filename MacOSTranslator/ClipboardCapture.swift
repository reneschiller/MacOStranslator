import Foundation
import Combine
import AppKit

/// The clipboard as seen by the shortcut trigger (M5).
///
/// The real implementation reads `NSPasteboard.general`; the unit tests use a
/// mock, so the capture pipeline never touches the real clipboard there.
protocol ClipboardCapturing: Sendable {
    /// Monotonic counter that increases on every clipboard change.
    var changeCount: Int { get }
    /// The clipboard's current text, or nil when it holds no string (e.g. an image).
    func currentText() -> String?
}

/// Real implementation over the general pasteboard.
final class SystemClipboardCapture: ClipboardCapturing, @unchecked Sendable {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    var changeCount: Int { pasteboard.changeCount }

    func currentText() -> String? { pasteboard.string(forType: .string) }
}

/// Writing to the clipboard (M6: the Copy button). The real implementation uses
/// `NSPasteboard.general`; the unit tests use a mock.
protocol ClipboardWriting: Sendable {
    /// Replaces the clipboard's text content.
    func setText(_ text: String)
}

/// Real implementation over the general pasteboard.
final class SystemClipboardWriter: ClipboardWriting, @unchecked Sendable {
    private let pasteboard: NSPasteboard

    init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    func setText(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// Detects whether the clipboard changed since a baseline change count (M5).
///
/// The user's own first press of the trigger chord performs the copy (or cut),
/// so the baseline is noted when that first press passes through. When the
/// second press fires the trigger, a moved change count means new text was
/// copied; an unchanged count means nothing was selected (or a secure field)
/// and the trigger must be silently ignored.
final class ClipboardChangeDetector: @unchecked Sendable {
    private let clipboard: ClipboardCapturing
    private let lock = NSLock()
    private var baselineChangeCount: Int

    init(clipboard: ClipboardCapturing) {
        self.clipboard = clipboard
        self.baselineChangeCount = clipboard.changeCount
    }

    /// Records the current change count as the baseline. Called when the first
    /// press of the chord passes through, before the user's copy happens.
    func noteBaseline() {
        lock.lock()
        baselineChangeCount = clipboard.changeCount
        lock.unlock()
    }

    /// Returns the new clipboard text when the clipboard changed since the
    /// baseline; nil when nothing changed (or the new content is not usable
    /// text). A nil result means: silently ignore the trigger.
    func captureIfChanged() -> String? {
        lock.lock()
        let count = clipboard.changeCount
        guard count != baselineChangeCount else {
            lock.unlock()
            return nil
        }
        // The change is consumed even when the content is not usable text.
        baselineChangeCount = count
        lock.unlock()
        guard let text = clipboard.currentText(),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }
}

/// Hand-off point between the global shortcut (AppDelegate) and the translator
/// window's view model (M5). A CurrentValueSubject is used so a translator
/// window that is opened only after the trigger still receives the captured text.
@MainActor
final class TriggeredTextStore {
    static let shared = TriggeredTextStore()

    /// The text captured by the last shortcut trigger; nil when there is none
    /// or it has been consumed by the translator window.
    let pendingText = CurrentValueSubject<String?, Never>(nil)
}
