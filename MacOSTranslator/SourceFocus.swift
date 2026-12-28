import AppKit

/// Issue #13: focuses the source text box on request.
///
/// The source box's text view registers itself here whenever it moves into a
/// window. Two kinds of requesters ask for focus: the app delegate (the
/// translator window was opened or raised via the menu bar) and the
/// translator view (after a button click or a dropdown change in the window,
/// and when the window appears).
///
/// Owner-explicit exception (issue #13): while the result pane holds a
/// non-empty selection — auto-selected after the global shortcut trigger or
/// manually selected by the user to copy it — focus must STAY on the result,
/// so Cmd+C/Cmd+V keep acting on the selected translation. A focus request is
/// therefore skipped when the current first responder is a read-only text
/// view with a non-empty selection.
@MainActor
final class SourceFocusRegistry {
    static let shared = SourceFocusRegistry()

    /// The source box's text view (weak — the window owns it).
    private weak var sourceTextView: NSTextView?
    /// Set by `requestFocus()`; cleared once the focus move has been decided
    /// (performed or deliberately skipped). Kept while the window content does
    /// not exist yet, so the request is retried when the text view registers.
    private var focusPending = false

    /// Issue #13 exception rule: focus may move to the source box UNLESS the
    /// current first responder is a read-only text view with a non-empty
    /// selection (the result pane with selected text).
    static func mayFocusSource(firstResponder: NSResponder?) -> Bool {
        guard let textView = firstResponder as? NSTextView else { return true }
        return textView.isEditable || textView.selectedRange().length == 0
    }

    /// Called by the source box's text view whenever it enters a window.
    func register(textView: NSTextView) {
        sourceTextView = textView
        performPendingFocus()
    }

    /// Asks for the source box to become the first responder. Deferred to the
    /// next main-queue tick so the triggering interaction (button action,
    /// picker menu) has finished first; remembered while the window content
    /// does not exist yet, so a freshly opened window still gets the focus.
    func requestFocus() {
        focusPending = true
        DispatchQueue.main.async { [weak self] in
            self?.performPendingFocus()
        }
    }

    /// Performs a pending focus request when the source text view and its
    /// window exist. A request blocked by the result-selection exception is
    /// dropped (the user deliberately keeps focus on the result); a request
    /// that cannot run yet (no window) stays pending for the registration.
    private func performPendingFocus() {
        guard focusPending, let textView = sourceTextView, let window = textView.window else { return }
        focusPending = false
        guard Self.mayFocusSource(firstResponder: window.firstResponder) else { return }
        window.makeFirstResponder(textView)
    }
}

/// Issue #13: the source box's text view. Reports every window attachment to
/// the SourceFocusRegistry so a pending focus request can be performed as
/// soon as the window exists (a freshly opened window's content is created
/// after the menu-bar request that opened it).
final class SourceFocusTextView: NSTextView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        SourceFocusRegistry.shared.register(textView: self)
    }
}
