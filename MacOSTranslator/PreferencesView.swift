import SwiftUI
import Sparkle

/// The Preferences window (shown in the app's Settings scene): preferred
/// target language, source language mode, and launch at login. Every change
/// is saved immediately and applies to the translator window right away.
struct PreferencesView: View {
    @ObservedObject private var preferences = Preferences.shared
    @StateObject private var recorder = ShortcutRecorder()
    /// A recorded chord awaiting confirmation because it is destructive (Cmd+X).
    @State private var pendingDestructiveChord: ShortcutChord?
    /// Shows the cut-chord warning alert (isPresented form works on every SDK).
    @State private var showDestructiveChordWarning = false

    var body: some View {
        // M6 acceptance: the page scrolls when the window is small and the
        // window is freely resizable (min/ideal sizes instead of a fixed one).
        ScrollView {
            Form {
            Section("Translation") {
                Picker("Preferred target language", selection: $preferences.preferredTargetLanguage) {
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(language)
                    }
                }
                // The fallback must differ from the target, so the current
                // target is not offered here.
                Picker("Fallback target language", selection: $preferences.fallbackLanguage) {
                    ForEach(SupportedLanguage.all.filter { $0 != preferences.preferredTargetLanguage }) { language in
                        Text(language.name).tag(language)
                    }
                }
                .help("Used when the source and target language would be the same. Must differ from the preferred target language.")
                Picker("Source language", selection: $preferences.sourceLanguageMode) {
                    ForEach(SourceLanguageMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                if preferences.sourceLanguageMode == .fixed {
                    // The fixed source must never equal the target language,
                    // so the current target is not offered here.
                    Picker("Fixed source language", selection: $preferences.fixedSourceLanguage) {
                        ForEach(SupportedLanguage.all.filter { $0 != preferences.preferredTargetLanguage }) { language in
                            Text(language.name).tag(language)
                        }
                    }
                }
            }
            Section("Text input") {
                // Issue #2: system spell checking in the source box.
                Toggle("Spell checking", isOn: $preferences.spellCheckingEnabled)
                    .help("Underlines misspelled words in the source box and offers corrections in the right-click menu.")
                Text("Underlines misspelled words in the source box (red squiggly line) and offers correction suggestions in the right-click menu, like in Notes or Mail. Uses the Mac's built-in spell checker, so it works offline. The spell-check language follows the selected source language; with \"Detect language\" the Mac detects it automatically.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("Autocorrection", isOn: $preferences.autocorrectionEnabled)
                    .help("Automatically replaces misspelled words while typing in the source box.")
                Text("Automatically replaces misspelled words while you type in the source box, like in Notes. Off by default, so nothing is ever replaced without your choice.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Both apply to the source box only — never to the translation — and take effect immediately, without restarting the app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Shortcut") {
                HStack {
                    Text("Trigger shortcut")
                    Spacer()
                    Text("Double \(preferences.triggerChord.displayString)")
                        .foregroundStyle(.secondary)
                    Button(recorder.isRecording ? "Press Cmd + a key…" : "Record…") {
                        if recorder.isRecording {
                            recorder.stop()
                        } else {
                            recorder.start { chord in
                                if chord.isDestructive {
                                    // Warn before saving a cut-based chord (Cmd+X).
                                    pendingDestructiveChord = chord
                                    showDestructiveChordWarning = true
                                } else {
                                    preferences.triggerChord = chord
                                }
                            }
                        }
                    }
                }
                Text("Press this shortcut twice quickly (within 0.5 s) in any app to open the translator. The first press still works normally; only the second press is used as the trigger. Requires Accessibility access.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Window") {
                // M7: pin the translator window above all other windows.
                Toggle("Floating window (always on top)", isOn: $preferences.alwaysOnTop)
                Text("Keeps the translator window above all other windows, so it is always visible.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // M7 owner acceptance: text size of both text panes.
                Picker("Text box font size", selection: $preferences.paneFontSize) {
                    ForEach(PaneFontSize.allCases) { size in
                        Text(size.displayName).tag(size)
                    }
                }
                .help("Applies to the source and the translation box.")
                Text("Applies immediately to both the source and the translation box.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // M9: automatic updates via Sparkle (standard options). The toggles
            // bind directly to the shared updater's real (persisted) properties,
            // so they always show Sparkle's actual values — including the choice
            // made in Sparkle's first-run popup.
            if let updater = SparkleUpdateController.shared?.updater {
                UpdatesSection(updater: updater)
            }
            Section("General") {
                Toggle("Launch at login", isOn: $preferences.launchAtLogin)
                Text("Starts MacOSTranslator automatically when you log in, so the global shortcut is always available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // M6 acceptance: reset the owner-specified defaults.
                Button("Reset to defaults") {
                    preferences.resetToDefaults()
                }
                .help("Restores: preferred target English, fallback German, source auto-detect, trigger double Cmd+C, floating window off, font size medium, spell checking on, autocorrection off.")
                Text("Restores the default settings: preferred target English, fallback German, source language auto-detect, the double Cmd+C trigger shortcut, floating window off, medium font size, spell checking on, and autocorrection off. Launch at login is left unchanged.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Changes are saved automatically and apply immediately.")
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 420, idealWidth: 480, maxWidth: .infinity,
               minHeight: 300, idealHeight: 460, maxHeight: .infinity)
        // The isPresented+Alert form compiles on every SwiftUI version (the
        // titled `_:item:actions:message:` overload is not available in older
        // SDKs such as the CI runner's Xcode 16.4).
        .alert(isPresented: $showDestructiveChordWarning) {
            Alert(
                title: Text("Use a cut shortcut?"),
                message: Text("With \(pendingDestructiveChord?.displayString ?? "") as the trigger, the first press cuts the selected text out of the other app and moves it into the translator."),
                primaryButton: .default(Text("Save \(pendingDestructiveChord?.displayString ?? "")")) {
                    if let chord = pendingDestructiveChord {
                        preferences.triggerChord = chord
                    }
                    pendingDestructiveChord = nil
                },
                secondaryButton: .cancel {
                    pendingDestructiveChord = nil
                }
            )
        }
    }
}

/// M9: the "Updates" section of Preferences. Both toggles bind DIRECTLY to the
/// shared SPUUpdater's real properties (which Sparkle persists in its standard
/// defaults), reading them live on every render and writing straight through on
/// toggle — so the section always reflects Sparkle's actual settings, including
/// a choice made in Sparkle's first-run popup, and toggling here really changes
/// Sparkle's behavior. "Check for updates now" calls the shared updater.
/// Sparkle shows its standard update dialog when an update is found;
/// Sparkle-installed updates arrive without the browser quarantine, so they
/// install without Gatekeeper warnings.
/// M10: the section also shows the current version (version + build number,
/// read from the app bundle) and, once the update feed has been read, the
/// newest available version from the feed.
private struct UpdatesSection: View {
    let updater: SPUUpdater
    /// M10: reads the newest available version from the update feed.
    @StateObject private var feedInfo = UpdateFeedInfoModel()

    var body: some View {
        Section("Updates") {
            // M10: current version including the build number.
            Text("Current version: \(AppVersion.versionWithBuild())")
            // M10: newest available version from the update feed, when known.
            if let newest = feedInfo.newestAvailable {
                Text("Newest available version: \(newest.displayString)")
            }
            Toggle("Check for updates automatically",
                   isOn: Binding(get: { updater.automaticallyChecksForUpdates },
                                 set: { updater.automaticallyChecksForUpdates = $0 }))
            Toggle("Install updates automatically",
                   isOn: Binding(get: { updater.automaticallyDownloadsUpdates },
                                 set: { updater.automaticallyDownloadsUpdates = $0 }))
            Button("Check for updates now") {
                updater.checkForUpdates()
            }
            Text("New versions of MacOSTranslator are downloaded and installed automatically. The first install still uses Install-Update.command from the release zip.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear { feedInfo.refresh() }
    }
}

#Preview {
    PreferencesView()
}
