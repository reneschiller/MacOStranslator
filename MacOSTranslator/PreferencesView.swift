import SwiftUI

/// The Preferences window (shown in the app's Settings scene): preferred
/// target language, source language mode, and launch at login. Every change
/// is saved immediately and applies to the translator window right away.
struct PreferencesView: View {
    @ObservedObject private var preferences = Preferences.shared

    var body: some View {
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
            Section("General") {
                Toggle("Launch at login", isOn: $preferences.launchAtLogin)
                Text("Starts MacOSTranslator automatically when you log in, so the global shortcut is always available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Changes are saved automatically and apply immediately.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 300)
    }
}

#Preview {
    PreferencesView()
}
