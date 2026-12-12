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
    }
}
