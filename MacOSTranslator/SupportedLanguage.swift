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
}
