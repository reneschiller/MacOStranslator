import Foundation

/// Runs an action after a short delay, collapsing rapid-fire calls into one.
///
/// Used so the app translates ~0.5 s after the user stops typing instead of
/// translating on every keystroke. Each `schedule` call cancels the pending
/// action and starts a fresh timer.
final class Debouncer: @unchecked Sendable {
    /// The delay in seconds before the scheduled action runs.
    let delay: TimeInterval

    private var workItem: DispatchWorkItem?
    private let lock = NSLock()

    init(delay: TimeInterval = 0.5) {
        self.delay = delay
    }

    /// Schedules `action` to run after `delay` seconds; a previously scheduled
    /// action that has not run yet is cancelled.
    func schedule(_ action: @escaping @Sendable () -> Void) {
        lock.lock()
        workItem?.cancel()
        let item = DispatchWorkItem(block: action)
        workItem = item
        lock.unlock()
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Cancels a pending action, if any. Used when a translation is triggered
    /// immediately (M5 shortcut flow) so the debounced copy does not run again.
    func cancel() {
        lock.lock()
        workItem?.cancel()
        workItem = nil
        lock.unlock()
    }
}
