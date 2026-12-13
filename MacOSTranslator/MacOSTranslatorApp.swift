import SwiftUI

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

        Window("Translator", id: "translator") {
            TranslatorView()
                .frame(minWidth: 700, minHeight: 360)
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
    /// Set by the App so the menu items can open SwiftUI windows.
    var openWindow: OpenWindowAction?

    /// Called from the App's body once at launch.
    func bind(_ action: OpenWindowAction) {
        openWindow = action
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "arrow.left.arrow.right.circle", accessibilityDescription: "MacOSTranslator")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(menuItem("Open Translator", action: #selector(openTranslator)))
        menu.addItem(menuItem("Preferences…", keyEquivalent: ",", action: #selector(openPreferences)))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(menuItem("Quit MacOSTranslator", keyEquivalent: "q", action: #selector(quit)))
        item.menu = menu
        statusItem = item
    }

    private func menuItem(_ title: String, keyEquivalent: String = "", action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    /// Activating the app when the menu opens keeps the app (and its window)
    /// active while the menu is open instead of demoting the window.
    func menuWillOpen(_ menu: NSMenu) {
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openTranslator() {
        openWindow?(id: "translator")
        // A menu bar app is not the active app, so the freshly opened window can
        // end up behind other apps' windows. Activate the app and bring the
        // translator window to the front explicitly (M1 behavior).
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "translator" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func openPreferences() {
        openWindow?(id: "preferences")
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "preferences" }) {
            window.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
