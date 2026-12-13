import SwiftUI

/// Entry point of the app.
///
/// The app lives in the menu bar only (LSUIElement, so there is no Dock icon
/// and no app menu). The menu bar icon offers "Open Translator" and "Quit";
/// the translator itself is a regular window with two panes.
@main
struct MacOSTranslatorApp: App {
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra("MacOSTranslator", systemImage: "arrow.left.arrow.right.circle") {
            Button("Open Translator") {
                openWindow(id: "translator")
                // A menu bar app is not the active app, so the freshly opened
                // window can end up behind other apps' windows. Activate the
                // app and bring the translator window to the front explicitly.
                NSApp.activate(ignoringOtherApps: true)
                if let window = NSApp.windows.first(where: { $0.identifier?.rawValue == "translator" }) {
                    window.makeKeyAndOrderFront(nil)
                }
            }
            Button("Preferences…") {
                // Opens the Settings scene declared below.
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
            }
            Divider()
            Button("Quit MacOSTranslator") {
                NSApp.terminate(nil)
            }
        }

        Window("Translator", id: "translator") {
            TranslatorView()
                .frame(minWidth: 700, minHeight: 360)
        }

        Settings {
            PreferencesView()
        }
    }
}
