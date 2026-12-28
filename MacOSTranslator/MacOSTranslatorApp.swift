import SwiftUI
import Combine

/// Entry point of the app.
///
/// The app lives in the menu bar only (LSUIElement, so there is no Dock icon
/// and no app menu). The menu bar icon and its menu are built with NSStatusItem
/// (see AppDelegate) rather than SwiftUI's MenuBarExtra, because MenuBarExtra
/// offers no reliable hook for "the menu is about to open" — and activating the
/// app at that moment is what keeps the translator window from being demoted
/// while the menu is open. Window opening still goes through SwiftUI's
/// openWindow action, which MenuBarExtra's "Open Translator" used successfully
/// in M1.
@main
struct MacOSTranslatorApp: App {
    @Environment(\.openWindow) private var openWindow
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Hand the window-opening action to the AppKit menu delegate so its
        // menu items can open SwiftUI windows. Idempotent; the `let _ =` keeps
        // the assignment out of the Scene result builder.
        let _ = appDelegate.bind(openWindow)

        // M6 acceptance: the window title shows the app name.
        // M10: the title bar shows the version including the build number,
        // e.g. "MacOSTranslator 1.1.0 (build 3)" (read from the app bundle).
        Window(AppVersion.menuTitle(), id: "translator") {
            // Issue #8: the content wrapper sizes the window for two panes
            // (~700 pt) or three panes with the AI pane (~1050 pt).
            TranslatorWindowContent()
        }

        Window("Preferences", id: "preferences") {
            PreferencesView()
        }
    }
}

/// Owns the menu bar status item and its menu.
///
/// Two owner-reported bugs are fixed here:
/// 1. "Preferences…" now opens a regular SwiftUI window via openWindow(id:),
///    the same mechanism that provably works for the translator window.
///    (NSApp.sendAction(showSettingsWindow:) did not open the Settings scene
///    from a menu bar app.)
/// 2. menuWillOpen activates the app, so opening the menu bar menu keeps the
///    app active and never pushes the translator window to the background.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private var accessibilityMenuItem: NSMenuItem?
    /// Watches for the double-press trigger system-wide (M4).
    private var shortcutMonitor: CGEventTapShortcutMonitor?
    /// Detects whether the clipboard changed on a trigger (M5).
    private let clipboardChangeDetector = ClipboardChangeDetector(clipboard: SystemClipboardCapture())
    /// Hands text captured by the trigger over to the translator window (M5).
    private let triggeredTextStore = TriggeredTextStore.shared
    /// Re-checks the Accessibility permission until it is granted.
    private var permissionPollTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    /// Set by the App so the menu items can open SwiftUI windows.
    var openWindow: OpenWindowAction?

    /// Called from the App's body once at launch.
    func bind(_ action: OpenWindowAction) {
        openWindow = action
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        // M7 owner request: the menu bar item shows the app icon (AppIcon.png),
        // scaled down to menu bar size; fall back to an SF symbol if missing.
        if let icon = NSImage(named: NSImage.Name("AppIcon")) {
            icon.size = NSSize(width: 18, height: 18)
            item.button?.image = icon
        } else {
            item.button?.image = NSImage(systemSymbolName: "arrow.left.arrow.right.circle", accessibilityDescription: "MacOSTranslator")
        }
        let menu = NSMenu()
        menu.delegate = self
        accessibilityMenuItem = menuItem("Accessibility Access Needed — Enable…", action: #selector(openAccessibilitySettings))
        menu.addItem(accessibilityMenuItem!)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Open Translator", action: #selector(openTranslator)))
        menu.addItem(menuItem("Preferences…", keyEquivalent: ",", action: #selector(openPreferences)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Quit MacOSTranslator", keyEquivalent: "q", action: #selector(quit)))
        // M8/M10: the app version including the build number sits at the
        // bottom of the menu bar menu, e.g. "MacOSTranslator 1.1.0 (build 3)".
        menu.addItem(NSMenuItem.separator())
        let versionItem = menuItem(AppVersion.menuTitle(), action: nil)
        versionItem.isEnabled = false
        menu.addItem(versionItem)
        item.menu = menu
        statusItem = item

        setupGlobalShortcut()
        setupAlwaysOnTop()
        // M9: start Sparkle automatic updates (feed URL and public key come
        // from the Info.plist SUFeedURL / SUPublicEDKey entries).
        SparkleUpdateController.shared = SparkleUpdateController()
    }

    // MARK: - M7: always-on-top (floating window)

    /// Pins the translator window above all other windows while the
    /// "Floating window" preference is on. Follows the preference live, so
    /// toggling it in Preferences applies immediately.
    private func setupAlwaysOnTop() {
        Preferences.shared.$alwaysOnTop
            .sink { [weak self] _ in self?.applyAlwaysOnTop() }
            .store(in: &cancellables)
        applyAlwaysOnTop()
    }

    /// Applies the current always-on-top preference to every translator window.
    private func applyAlwaysOnTop() {
        let level: NSWindow.Level = Preferences.shared.alwaysOnTop ? .floating : .normal
        for window in NSApp.windows where window.identifier?.rawValue == "translator" {
            window.level = level
        }
    }

    // MARK: - M4: global shortcut

    /// Creates the keyboard monitor, starts it when the Accessibility
    /// permission is granted, and keeps watching the permission until it is.
    private func setupGlobalShortcut() {
        let monitor = CGEventTapShortcutMonitor(chord: Preferences.shared.triggerChord)
        monitor.onTrigger = { [weak self] in
            // A double-press of the chord fires the M5 capture pipeline.
            DispatchQueue.main.async { self?.handleShortcutTrigger() }
        }
        monitor.onFirstPress = { [weak self] in
            // The first press passes through and performs the user's copy/cut;
            // note the clipboard state before that happens as the baseline.
            DispatchQueue.main.async { self?.clipboardChangeDetector.noteBaseline() }
        }
        shortcutMonitor = monitor
        // Follow a newly recorded chord from the Preferences window.
        Preferences.shared.$triggerChord
            .sink { monitor.setChord($0) }
            .store(in: &cancellables)
        updateShortcutMonitoring()
        // Poll while the permission is missing so the tap starts as soon as
        // the user grants it in System Settings (also re-checked on menu open).
        permissionPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.updateShortcutMonitoring() }
        }
        // First run: explain in plain language why Accessibility is needed.
        DispatchQueue.main.async {
            self.showAccessibilityExplanationIfNeeded()
        }
    }

    /// M5: runs when the double-press trigger fires. Reads the clipboard only
    /// if it changed since the first press copied something; when nothing was
    /// selected the trigger is silently ignored (no window, no message). When
    /// text was captured, it is handed to the translator window, which fills
    /// its source box and translates into the preferred target language.
    private func handleShortcutTrigger() {
        guard let text = clipboardChangeDetector.captureIfChanged() else { return }
        triggeredTextStore.pendingText.send(text)
        openTranslator()
    }

    /// Starts or stops the event tap depending on the Accessibility permission.
    private func updateShortcutMonitoring() {
        guard let monitor = shortcutMonitor else { return }
        if AccessibilityTrust.isTrusted() {
            if !monitor.isRunning { monitor.start() }
        } else if monitor.isRunning {
            monitor.stop()
        }
        accessibilityMenuItem?.isHidden = AccessibilityTrust.isTrusted()
    }

    /// One-time first-run explanation of the Accessibility permission, with a
    /// button that opens the right System Settings pane (SPEC.md section 7).
    private func showAccessibilityExplanationIfNeeded() {
        let defaults = UserDefaults.standard
        let key = "hasShownAccessibilityExplanation"
        guard !defaults.bool(forKey: key), !AccessibilityTrust.isTrusted() else { return }
        defaults.set(true, forKey: key)
        let alert = NSAlert()
        alert.messageText = "MacOSTranslator needs Accessibility access"
        alert.informativeText = """
        To detect the global shortcut (for example pressing Cmd+C twice quickly) in any app, \
        macOS requires Accessibility permission for MacOSTranslator. The first press always works \
        normally — only the second press within half a second is used as the trigger. \
        You can grant the permission in System Settings › Privacy & Security › Accessibility.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Not Now")
        if alert.runModal() == .alertFirstButtonReturn {
            AccessibilityTrust.openSettings()
        }
        updateShortcutMonitoring()
    }

    @objc private func openAccessibilitySettings() {
        AccessibilityTrust.openSettings()
    }

    private func menuItem(_ title: String, keyEquivalent: String = "", action: Selector?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    /// Activating the app when the menu opens keeps the app (and its windows)
    /// active while the menu is open instead of demoting them.
    func menuWillOpen(_ menu: NSMenu) {
        NSApp.activate(ignoringOtherApps: true)
        updateShortcutMonitoring()
        raiseVisibleAppWindows()
        // Issue #13: raising the translator window by clicking the menu bar
        // icon also focuses its source box (the registry skips the focus move
        // while the result pane holds a selection).
        SourceFocusRegistry.shared.requestFocus()
    }

    /// Whenever the app becomes active, bring its open windows forward so
    /// none is left behind another app's windows.
    func applicationDidBecomeActive(_ notification: Notification) {
        raiseVisibleAppWindows()
    }

    /// Brings the app's windows that are already on screen to the front. A
    /// window the user closed is no longer visible and must NOT be reopened
    /// (owner-reported bug: closing Preferences, then triggering the shortcut
    /// re-opened it). The window with `focusedIdentifier` (if any) becomes
    /// the key window; the others are simply raised.
    private func raiseVisibleAppWindows(focusedIdentifier: String? = nil) {
        for window in NSApp.windows
        where window.isVisible
            && (window.identifier?.rawValue == "translator" || window.identifier?.rawValue == "preferences") {
            if let focusedIdentifier, window.identifier?.rawValue == focusedIdentifier {
                window.makeKeyAndOrderFront(nil)
            } else {
                window.orderFront(nil)
            }
        }
    }

    /// Raises exactly one of the app's windows, and only if it exists.
    private func raiseAppWindow(_ identifier: String) {
        guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue == identifier }) else { return }
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openTranslator() {
        openWindow?(id: "translator")
        // A menu bar app is not the active app, so the freshly opened window can
        // end up behind other apps' windows. Activate the app and bring the
        // translator window to the front explicitly (M1 behavior). Only the
        // translator window is touched: the shortcut trigger and this menu item
        // must never reopen a Preferences window the user closed.
        NSApp.activate(ignoringOtherApps: true)
        raiseAppWindow("translator")
        // M7: re-apply the floating level in case the window was just opened.
        applyAlwaysOnTop()
        // Issue #13: when the translator window is opened (menu item or global
        // shortcut), the source box becomes the first responder so typing works
        // immediately. The registry skips the focus move while the result pane
        // holds a selection, so the shortcut flow keeps its preselected result.
        SourceFocusRegistry.shared.requestFocus()
    }

    @objc private func openPreferences() {
        openWindow?(id: "preferences")
        NSApp.activate(ignoringOtherApps: true)
        raiseAppWindow("preferences")
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
