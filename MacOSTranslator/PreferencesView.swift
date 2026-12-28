import SwiftUI
import Sparkle

/// The Preferences window (shown in the app's Settings scene): preferred
/// target language, source language mode, and launch at login. Every change
/// is saved immediately and applies to the translator window right away.
struct PreferencesView: View {
    @ObservedObject private var preferences = Preferences.shared
    @StateObject private var recorder = ShortcutRecorder()
    /// Issue #6: the optional AI provider settings ("AI translation" section).
    @StateObject private var aiSettings = AIProviderSettings.shared
    /// The API key being typed (masked unless the user shows it).
    @State private var enteredAPIKey = ""
    @State private var showAPIKey = false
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
                // Issue #14: the second preferred target language, pinned next
                // to the first at the top of the window's language dropdowns.
                // The two must differ — picking the same language moves the
                // other one to a different language automatically (same
                // validation style as the old fallback rule).
                Picker("Second preferred target language", selection: $preferences.secondPreferredTargetLanguage) {
                    ForEach(SupportedLanguage.all) { language in
                        Text(language.name).tag(language)
                    }
                }
                .help("Pinned at the top of the language dropdowns next to the first preferred language. The small switch button next to the target dropdown in the translator window toggles the target between the two. Must be different from the first preferred language — if you pick the same, the other one moves to a different language automatically.")
                Text("Both preferred languages appear at the top of the language dropdowns in the translator window, and the small switch button next to the target dropdown toggles the target language between them (e.g. to jump between translating and same-language optimizing). The global shortcut still translates into the first preferred language.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Source language", selection: $preferences.sourceLanguageMode) {
                    ForEach(SourceLanguageMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                if preferences.sourceLanguageMode == .fixed {
                    // Issue #10: the fixed source may equal the preferred
                    // target language (same-language optimization), so all
                    // languages are offered here.
                    Picker("Fixed source language", selection: $preferences.fixedSourceLanguage) {
                        ForEach(SupportedLanguage.all) { language in
                            Text(language.name).tag(language)
                        }
                    }
                    .help("May be the same as the preferred target language — the offline pane then shows \"nothing to translate\" and the AI pane polishes the text in that language.")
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
            // Issue #6 (sub-issue of #5): optional AI translation next to the
            // built-in Apple translation. The user configures their own
            // provider here; the API key is stored in the macOS Keychain only.
            Section("AI translation") {
                Picker("Provider", selection: $aiSettings.preset) {
                    ForEach(AIProviderPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .help("Mistral, OpenAI, and OpenRouter (which also provides Claude models) come preconfigured; Custom lets you enter any OpenAI-compatible address.")
                TextField("Base URL", text: $aiSettings.baseURLString)
                    .disabled(aiSettings.preset != .custom)
                    .help("Prefilled by the provider preset; editable only with the Custom provider.")
                HStack {
                    if showAPIKey {
                        TextField("API key", text: $enteredAPIKey)
                    } else {
                        SecureField("API key", text: $enteredAPIKey)
                    }
                    Button(showAPIKey ? "Hide" : "Show") { showAPIKey.toggle() }
                        .help("Shows or hides the typed key while you enter it.")
                }
                if aiSettings.hasStoredAPIKey {
                    Text("An API key is stored securely in your Mac's Keychain — it is never saved in plain text anywhere.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Remove key") {
                        aiSettings.removeAPIKey()
                        enteredAPIKey = ""
                    }
                    .help("Deletes the stored key from the Keychain.")
                } else {
                    Button("Save key") {
                        if aiSettings.saveAPIKey(enteredAPIKey) {
                            enteredAPIKey = ""
                        }
                    }
                    .disabled(enteredAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Stores the key in the macOS Keychain only, then loads the provider's model list.")
                    Text("The key is stored in the macOS Keychain only, survives app relaunches, and is never shown in plain text or saved anywhere else.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if aiSettings.hasStoredAPIKey {
                    HStack {
                        Button("Refresh model list") { aiSettings.refreshModels() }
                        if aiSettings.isFetchingModels {
                            ProgressView().controlSize(.small)
                        }
                    }
                    if !aiSettings.availableModels.isEmpty {
                        Picker("Model", selection: $aiSettings.model) {
                            ForEach(aiSettings.availableModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                    } else {
                        // Free-text fallback when the model list could not be loaded.
                        TextField("Model", text: $aiSettings.model)
                            .help("Enter the model name manually when the provider's model list could not be loaded.")
                    }
                    if let error = aiSettings.modelsFetchError {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Text(AIProviderSettings.privacyNote)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .onAppear {
                aiSettings.refreshHasStoredAPIKey()
            }
            .onChange(of: aiSettings.preset) { _ in
                // After a provider change, reload the model list when configured.
                if aiSettings.hasStoredAPIKey { aiSettings.refreshModels() }
            }
            .onChange(of: aiSettings.baseURLString) { _ in
                if aiSettings.hasStoredAPIKey { aiSettings.refreshModels() }
            }
            // Automatic updates via Sparkle: the app checks for updates on its
            // own; an update is installed only when the user confirms it in
            // Sparkle's update dialog (issue #4 — no auto-install). The toggle
            // binds directly to the shared updater's real (persisted) property,
            // so it always shows Sparkle's actual value.
            if let controller = SparkleUpdateController.shared {
                UpdatesSection(updater: controller.updater, promptStore: controller.promptStore)
            }
            Section("General") {
                Toggle("Launch at login", isOn: $preferences.launchAtLogin)
                Text("Starts MacOSTranslator automatically when you log in, so the global shortcut is always available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // M6 acceptance: reset the owner-specified defaults.
                // Issue #6: also resets the AI provider settings (provider,
                // base URL, model) — but NOT the stored API key (the Keychain
                // entry is kept).
                Button("Reset to defaults") {
                    preferences.resetToDefaults()
                    aiSettings.resetToDefaults()
                }
                .help("Restores: preferred targets English + German, source auto-detect, trigger double Cmd+C, floating window off, font size medium, spell checking on, autocorrection off, AI provider Mistral with an empty model. The stored AI API key is kept.")
                Text("Restores the default settings: preferred target languages English and German, source language auto-detect, the double Cmd+C trigger shortcut, floating window off, medium font size, spell checking on, autocorrection off, and the AI provider settings (provider, base URL, model). Launch at login and the stored AI API key are left unchanged.")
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

/// The "Updates" section of Preferences. The "Check for updates
/// automatically" toggle binds DIRECTLY to the shared SPUUpdater's real
/// property (which Sparkle persists in its standard defaults), reading it live
/// on every render and writing straight through on toggle — so the section
/// always reflects Sparkle's actual setting. "Check for updates now" calls the
/// shared updater. Whenever a check detects a new version, a popup asks the
/// user to install or skip, and this section additionally offers an
/// "Install update" button that triggers the installation (issue #5; issue #4:
/// there is no auto-install, Sparkle never downloads/installs silently).
/// Sparkle-installed updates arrive without the browser quarantine, so they
/// install without Gatekeeper warnings.
/// M10: the section also shows the current version (version + build number,
/// read from the app bundle) and, once the update feed has been read, the
/// newest available version from the feed.
private struct UpdatesSection: View {
    let updater: SPUUpdater
    /// Issue #5: the update found by the latest check, if any.
    @ObservedObject var promptStore: PendingUpdateStore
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
            // Issue #5: when a check (automatic or "Check for updates now")
            // detected a new version, offer an install button that triggers it.
            if let pending = promptStore.pendingUpdate {
                Button("Install update \(pending.displayString)") {
                    promptStore.installPendingUpdate()
                }
            }
            Button("Check for updates now") {
                updater.checkForUpdates()
            }
            Text("When a new version is available, the app shows a popup asking whether to install it — the update is installed only when you click install (in the popup or here). The first install still uses Install-Update.command from the release zip.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .onAppear { feedInfo.refresh() }
    }
}

#Preview {
    PreferencesView()
}
