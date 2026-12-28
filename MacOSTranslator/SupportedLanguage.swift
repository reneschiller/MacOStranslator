import Foundation

/// A language the app offers in the dropdowns.
///
/// M2 uses a hardcoded list of the languages Apple's on-device Translation
/// framework supports. `code` is an ISO language code that maps directly to
/// `Translation.Language(localeIdentifier:)` and to `NLLanguage` raw values, so
/// the same value is used for translating and for displaying the detected
/// source language.
struct SupportedLanguage: Identifiable, Hashable, Equatable, Sendable {
    /// ISO language code, e.g. "de" or "zh-Hans".
    let code: String
    /// Human-readable name shown in the dropdown, e.g. "German".
    let name: String

    var id: String { code }

    /// All languages offered in the dropdowns (the on-device set, ~20 languages).
    static let all: [SupportedLanguage] = [
        SupportedLanguage(code: "ar", name: "Arabic"),
        SupportedLanguage(code: "zh-Hans", name: "Chinese (Simplified)"),
        SupportedLanguage(code: "zh-Hant", name: "Chinese (Traditional)"),
        SupportedLanguage(code: "nl", name: "Dutch"),
        SupportedLanguage(code: "en", name: "English"),
        SupportedLanguage(code: "fr", name: "French"),
        SupportedLanguage(code: "de", name: "German"),
        SupportedLanguage(code: "hi", name: "Hindi"),
        SupportedLanguage(code: "id", name: "Indonesian"),
        SupportedLanguage(code: "it", name: "Italian"),
        SupportedLanguage(code: "ja", name: "Japanese"),
        SupportedLanguage(code: "ko", name: "Korean"),
        SupportedLanguage(code: "pl", name: "Polish"),
        SupportedLanguage(code: "pt", name: "Portuguese"),
        SupportedLanguage(code: "ru", name: "Russian"),
        SupportedLanguage(code: "es", name: "Spanish"),
        SupportedLanguage(code: "th", name: "Thai"),
        SupportedLanguage(code: "tr", name: "Turkish"),
        SupportedLanguage(code: "uk", name: "Ukrainian"),
        SupportedLanguage(code: "vi", name: "Vietnamese"),
    ]

    /// Convenience accessors for commonly used languages.
    static let english = SupportedLanguage(code: "en", name: "English")
    static let german = SupportedLanguage(code: "de", name: "German")

    /// Looks a language up by its ISO code; returns nil for unknown codes.
    static func with(code: String) -> SupportedLanguage? {
        all.first { $0.code == code }
    }

    /// Issue #14: the languages a window dropdown shows — the two preferred
    /// languages pinned at the top, then (after a divider in the UI) all
    /// remaining supported languages in their normal order. Pure, so the unit
    /// tests can verify the ordering without any UI. If the two preferred
    /// languages were ever equal (the Preferences validation prevents this),
    /// the pinned list simply contains that language once.
    static func dropdownLanguages(firstPreferred: SupportedLanguage, secondPreferred: SupportedLanguage) -> (pinned: [SupportedLanguage], rest: [SupportedLanguage]) {
        var pinned: [SupportedLanguage] = []
        for language in [firstPreferred, secondPreferred] where !pinned.contains(language) {
            pinned.append(language)
        }
        let rest = all.filter { !pinned.contains($0) }
        return (pinned, rest)
    }
}

/// Maps the translator's source language to the language identifier the
/// macOS system spell checker (NSSpellChecker) uses (issue #2).
///
/// The spell checker runs fully offline with the dictionaries macOS ships.
/// A nil result means "let the system detect the language automatically"
/// (the text view's "Automatic by Language" mode).
enum SpellCheckLanguage {
    /// The NSSpellChecker language identifiers for the languages the Mac's
    /// built-in spell checker has dictionaries for, keyed by the app's ISO
    /// language codes.
    private static let checkerLanguages: [String: String] = [
        "ar": "ar",
        "zh-Hans": "zh-Hans",
        "zh-Hant": "zh-Hant",
        "nl": "nl",
        "en": "en",
        "fr": "fr",
        "de": "de",
        "hi": "hi",
        "id": "id",
        "it": "it",
        "ja": "ja",
        "ko": "ko",
        "pl": "pl",
        "pt": "pt",
        "ru": "ru",
        "es": "es",
        "th": "th",
        "tr": "tr",
        "uk": "uk",
        "vi": "vi",
    ]

    /// The spell-check language identifier for a language code, or nil when
    /// the system spell checker has no dictionary for it (fall back to
    /// automatic detection).
    static func forCode(_ code: String) -> String? {
        checkerLanguages[code]
    }

    /// The spell-check language for the selected source language. A nil source
    /// ("Detect language") means the system detects the language on its own.
    static func forSource(_ source: SupportedLanguage?) -> String? {
        guard let source else { return nil }
        return forCode(source.code)
    }
}
