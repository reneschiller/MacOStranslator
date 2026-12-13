import Foundation
import NaturalLanguage
import Translation

/// Errors the translation pipeline can produce.
enum TranslationError: Error, Equatable {
    case emptyText
    case unsupportedLanguagePair
    case modelUnavailable
    case systemTooOld
    case translationFailed
}

extension TranslationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .emptyText:
            return "Please enter some text to translate."
        case .unsupportedLanguagePair:
            return "This language pair is not supported on this device."
        case .modelUnavailable:
            return "The on-device language model for this pair is not downloaded yet."
        case .systemTooOld:
            return "On-device translation is not available on this version of macOS."
        case .translationFailed:
            return "Translation failed. Please try again."
        }
    }
}

/// The translation engine behind the app.
///
/// The app uses `SystemTranslationService` (Apple's on-device Translation
/// framework); the unit tests use a mock, so no real model is needed there.
protocol TranslationService: Sendable {
    /// Translates `text` into `target`. A nil `source` means auto-detect.
    func translate(text: String, from source: SupportedLanguage?, to target: SupportedLanguage) async throws -> String
    /// Best-effort detection of the language of `text`, for display purposes.
    func detectLanguage(for text: String) -> SupportedLanguage?
}

/// Real implementation backed by Apple's on-device Translation framework.
final class SystemTranslationService: TranslationService {

    func translate(text: String, from source: SupportedLanguage?, to target: SupportedLanguage) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw TranslationError.emptyText
        }
        // Resolve the source language: the user's pick, or auto-detect when nil.
        let resolvedSource: SupportedLanguage
        if let source {
            resolvedSource = source
        } else {
            guard let detected = detectLanguage(for: text) else {
                throw TranslationError.unsupportedLanguagePair
            }
            resolvedSource = detected
        }
        // TranslationSession, its Configuration and translate(_:) are available
        // since macOS 15.0 — the deployment target — so the engine itself needs no
        // availability gate. The one API we use that the Xcode 27 SDK marks macOS 26+
        // is the installedSource:target: initializer, so only that call is guarded.
        guard #available(macOS 26.0, *) else {
            throw TranslationError.systemTooOld
        }
        let session = TranslationSession(
            installedSource: Locale.Language(languageCode: Locale.LanguageCode(resolvedSource.code)),
            target: Locale.Language(languageCode: Locale.LanguageCode(target.code))
        )
        do {
            let response = try await session.translate(text)
            return response.targetText
        } catch let error as TranslationError {
            throw error
        } catch {
            throw TranslationError.translationFailed
        }
    }

    func detectLanguage(for text: String) -> SupportedLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        let raw = dominant.rawValue
        return SupportedLanguage.all.first { $0.code == raw }
            ?? SupportedLanguage.all.first { raw.hasPrefix($0.code) || $0.code.hasPrefix(raw) }
    }
}
