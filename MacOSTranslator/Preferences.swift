import Foundation
import Combine
import ServiceManagement

/// How the source language is chosen: detected automatically from the text,
/// or fixed to one language.
enum SourceLanguageMode: String, CaseIterable, Identifiable, Sendable {
    case autoDetect = "autoDetect"
    case fixed = "fixed"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .autoDetect: return "Auto-detect"
        case .fixed: return "Fixed language"
        }
    }
}

/// Text size for the translator's two text panes (M7 owner acceptance).
enum PaneFontSize: String, CaseIterable, Identifiable, Sendable {
    case small = "small"
    case medium = "medium"
    case large = "large"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        }
    }

    /// Point size applied to both panes. Medium matches the system text size,
    /// so the default appearance is unchanged.
    var pointSize: Double {
        switch self {
        case .small: return 12
        case .medium: return 13
        case .large: return 16
        }
    }
}

/// The app's preferences, persisted in UserDefaults (the same store AppStorage
/// uses). Every change is written through immediately, and a fresh instance
/// loaded from the same store sees the saved values (round-trip).
///
/// M3 adds: preferred target language, source language mode, fallback language,
/// and launch at login. The translator window reads these on startup and
/// follows changes made here. Unit tests create instances with an isolated
/// UserDefaults suite.
///
/// Main-actor isolated: preferences are only ever read and changed from the
/// UI (translator window, preferences window) and the tests.
@MainActor
final class Preferences: ObservableObject {
    /// The app-wide instance, backed by UserDefaults.standard.
    static let shared = Preferences()

    private let defaults: UserDefaults

    /// UserDefaults keys. Internal so the tests can seed raw values.
    enum Keys {
        static let preferredTargetLanguageCode = "preferredTargetLanguageCode"
        static let sourceLanguageMode = "sourceLanguageMode"
        static let fixedSourceLanguageCode = "fixedSourceLanguageCode"
        static let fallbackLanguageCode = "fallbackLanguageCode"
        static let launchAtLogin = "launchAtLogin"
        static let alwaysOnTop = "alwaysOnTop"
        static let paneFontSize = "paneFontSize"
        static let spellCheckingEnabled = "spellCheckingEnabled"
        static let autocorrectionEnabled = "autocorrectionEnabled"
        // Issue #8: whether the optional third (AI) pane is shown in the
        // translator window. Only ever visible when an AI API key is stored.
        static let aiPaneVisible = "aiPaneVisible"
        static let triggerShortcutKey = "triggerShortcutKey"
        static let triggerShortcutModifiers = "triggerShortcutModifiers"
        // Legacy keys from the first M4 build (hardware key code based).
        static let legacyTriggerShortcutKeyCode = "triggerShortcutKeyCode"
    }

    /// Language translations go into (default: English; owner-specified M6 default).
    @Published var preferredTargetLanguage: SupportedLanguage {
        didSet {
            defaults.set(preferredTargetLanguage.code, forKey: Keys.preferredTargetLanguageCode)
            // The fallback language must never equal the target language.
            if fallbackLanguage == preferredTargetLanguage {
                fallbackLanguage = Self.languageDifferent(from: preferredTargetLanguage, preferring: .english)
            }
            // The fixed source language must never equal the target language.
            if sourceLanguageMode == .fixed && fixedSourceLanguage == preferredTargetLanguage {
                fixedSourceLanguage = Self.languageDifferent(from: preferredTargetLanguage, preferring: fallbackLanguage)
            }
        }
    }

    /// Auto-detect the source language or use a fixed one (default: auto-detect).
    @Published var sourceLanguageMode: SourceLanguageMode {
        didSet { defaults.set(sourceLanguageMode.rawValue, forKey: Keys.sourceLanguageMode) }
    }

    /// The source language used while `sourceLanguageMode` is `.fixed` (default: English).
    @Published var fixedSourceLanguage: SupportedLanguage {
        didSet { defaults.set(fixedSourceLanguage.code, forKey: Keys.fixedSourceLanguageCode) }
    }

    /// Language used when the source language equals the target language (default: German).
    @Published var fallbackLanguage: SupportedLanguage {
        didSet { defaults.set(fallbackLanguage.code, forKey: Keys.fallbackLanguageCode) }
    }

    /// A supported language different from `language`, preferring `preferred` when it differs.
    static func languageDifferent(from language: SupportedLanguage, preferring preferred: SupportedLanguage) -> SupportedLanguage {
        if preferred != language { return preferred }
        if .english != language { return .english }
        return SupportedLanguage.all.first { $0 != language }!
    }

    /// The global trigger chord (M4): pressed twice within 500 ms in any app
    /// to fire the shortcut. Default: double Command+C. The key is stored as the
    /// character on the user's keyboard layout, so it survives layout changes.
    @Published var triggerChord: ShortcutChord {
        didSet {
            defaults.set(triggerChord.key, forKey: Keys.triggerShortcutKey)
            defaults.set(Int(triggerChord.modifiers), forKey: Keys.triggerShortcutModifiers)
        }
    }

    /// Start the app automatically at login (default: off).
    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            applyLaunchAtLogin()
        }
    }

    /// Pin the translator window above all other windows (M7, default: off).
    @Published var alwaysOnTop: Bool {
        didSet { defaults.set(alwaysOnTop, forKey: Keys.alwaysOnTop) }
    }

    /// Text size of the translator's source and translation panes (M7 owner
    /// acceptance, default: medium). Applied live to both panes.
    @Published var paneFontSize: PaneFontSize {
        didSet { defaults.set(paneFontSize.rawValue, forKey: Keys.paneFontSize) }
    }

    /// Continuous spell checking in the source box (issue #2, default: on).
    /// Applied live, without restarting the app.
    @Published var spellCheckingEnabled: Bool {
        didSet { defaults.set(spellCheckingEnabled, forKey: Keys.spellCheckingEnabled) }
    }

    /// Automatic spelling correction while typing in the source box (issue #2,
    /// default: off — nothing is ever replaced on its own unless the user
    /// turns this on). Applied live, without restarting the app.
    @Published var autocorrectionEnabled: Bool {
        didSet { defaults.set(autocorrectionEnabled, forKey: Keys.autocorrectionEnabled) }
    }

    /// Whether the optional third (AI) pane is shown in the translator window
    /// (issue #8, default: on). The pane is only ever visible when an AI API
    /// key is stored; this toggle is the user's show/hide choice.
    @Published var aiPaneVisible: Bool {
        didSet { defaults.set(aiPaneVisible, forKey: Keys.aiPaneVisible) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let targetCode = defaults.string(forKey: Keys.preferredTargetLanguageCode)
        self.preferredTargetLanguage = targetCode.flatMap { SupportedLanguage.with(code: $0) } ?? .english
        let modeRaw = defaults.string(forKey: Keys.sourceLanguageMode)
        self.sourceLanguageMode = modeRaw.flatMap { SourceLanguageMode(rawValue: $0) } ?? .autoDetect
        let fixedCode = defaults.string(forKey: Keys.fixedSourceLanguageCode)
        self.fixedSourceLanguage = fixedCode.flatMap { SupportedLanguage.with(code: $0) } ?? .english
        let fallbackCode = defaults.string(forKey: Keys.fallbackLanguageCode)
        self.fallbackLanguage = fallbackCode.flatMap { SupportedLanguage.with(code: $0) } ?? .german
        let chordModifiers = UInt(defaults.integer(forKey: Keys.triggerShortcutModifiers))
        let mods = chordModifiers != 0 ? chordModifiers : ModifierFlag.command.rawValue
        if let key = defaults.string(forKey: Keys.triggerShortcutKey), !key.isEmpty {
            self.triggerChord = ShortcutChord(key: key, modifiers: mods)
        } else if defaults.integer(forKey: Keys.legacyTriggerShortcutKeyCode) != 0 {
            // Migrate a chord stored by the first M4 build (hardware key code,
            // labeled with the US layout — best effort).
            let legacyCode = UInt16(defaults.integer(forKey: Keys.legacyTriggerShortcutKeyCode))
            self.triggerChord = ShortcutChord(key: ShortcutChord.keyNames[legacyCode] ?? "Key \(legacyCode)", modifiers: mods)
        } else {
            self.triggerChord = .default
        }
        self.launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        self.alwaysOnTop = defaults.bool(forKey: Keys.alwaysOnTop)
        let fontSizeRaw = defaults.string(forKey: Keys.paneFontSize)
        self.paneFontSize = fontSizeRaw.flatMap { PaneFontSize(rawValue: $0) } ?? .medium
        // Absent key means the default: spell checking on, autocorrection off.
        if defaults.object(forKey: Keys.spellCheckingEnabled) == nil {
            self.spellCheckingEnabled = true
        } else {
            self.spellCheckingEnabled = defaults.bool(forKey: Keys.spellCheckingEnabled)
        }
        self.autocorrectionEnabled = defaults.bool(forKey: Keys.autocorrectionEnabled)
        // Absent key means the default: the AI pane is shown (when configured).
        if defaults.object(forKey: Keys.aiPaneVisible) == nil {
            self.aiPaneVisible = true
        } else {
            self.aiPaneVisible = defaults.bool(forKey: Keys.aiPaneVisible)
        }
    }

    /// The source language the translator should use: nil means auto-detect.
    var effectiveSourceLanguage: SupportedLanguage? {
        sourceLanguageMode == .fixed ? fixedSourceLanguage : nil
    }

    /// The owner-specified defaults (M6 acceptance): preferred target English,
    /// fallback German, source auto-detect, trigger double Cmd+C. The
    /// fixed-source language is also reset to its default (English); the
    /// launch-at-login toggle is left untouched.
    static var defaultPreferredTargetLanguage: SupportedLanguage { .english }
    static var defaultFallbackLanguage: SupportedLanguage { .german }
    static var defaultFixedSourceLanguage: SupportedLanguage { .english }
    static var defaultSourceLanguageMode: SourceLanguageMode { .autoDetect }
    static var defaultTriggerChord: ShortcutChord { .default }
    /// M7: the floating-window default (off).
    static var defaultAlwaysOnTop: Bool { false }
    /// M7 owner acceptance: the text-pane font-size default (medium).
    static var defaultPaneFontSize: PaneFontSize { .medium }
    /// Issue #2: spell checking in the source box defaults to on.
    static var defaultSpellCheckingEnabled: Bool { true }
    /// Issue #2: automatic spelling correction defaults to off.
    static var defaultAutocorrectionEnabled: Bool { false }
    /// Issue #8: the AI pane is shown by default (when an API key is stored).
    /// "Reset to defaults" deliberately leaves this toggle unchanged, like the
    /// launch-at-login toggle and the stored AI API key.
    static var defaultAIPaneVisible: Bool { true }

    /// Restores the owner-specified defaults (M6: "Reset to defaults" button in
    /// Preferences). Order matters: the source mode is set to auto-detect
    /// first so the fixed-source guard does not fire, and the fallback is set
    /// after the target so the fallback != target guard ends satisfied
    /// (German fallback vs English target). Launch at login is left unchanged.
    func resetToDefaults() {
        sourceLanguageMode = Self.defaultSourceLanguageMode
        fixedSourceLanguage = Self.defaultFixedSourceLanguage
        preferredTargetLanguage = Self.defaultPreferredTargetLanguage
        fallbackLanguage = Self.defaultFallbackLanguage
        triggerChord = Self.defaultTriggerChord
        alwaysOnTop = Self.defaultAlwaysOnTop
        paneFontSize = Self.defaultPaneFontSize
        spellCheckingEnabled = Self.defaultSpellCheckingEnabled
        autocorrectionEnabled = Self.defaultAutocorrectionEnabled
    }

    /// Registers or unregisters the app as a login item. Best effort: where
    /// login-item registration is not possible (e.g. inside unit tests) the
    /// error is swallowed; the preference value itself is still stored.
    private func applyLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Not surfaced to the user: the toggle still reflects the stored preference.
        }
    }
}
