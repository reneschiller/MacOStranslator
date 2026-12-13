import Foundation
import Combine

/// Drives the translator window: holds the texts and selected languages, asks
/// the translation service for results, and auto-translates shortly after the
/// user stops typing.
///
/// This file deliberately uses only Foundation/Combine (no SwiftUI) so the
/// unit tests can compile it directly and exercise it with a mock service.
@MainActor
final class TranslatorViewModel: ObservableObject {
    @Published var sourceText: String = "" {
        didSet { scheduleAutoTranslate() }
    }
    @Published var translation: String = ""
    /// nil means "Detect language" (auto-detect).
    @Published var sourceLanguage: SupportedLanguage? = nil
    @Published var targetLanguage: SupportedLanguage = .german
    @Published var detectedLanguage: SupportedLanguage? = nil
    @Published var isTranslating: Bool = false
    @Published var errorMessage: String? = nil

    private let service: TranslationService
    private let debouncer: Debouncer

    init(service: TranslationService, debouncer: Debouncer = Debouncer()) {
        self.service = service
        self.debouncer = debouncer
    }

    /// Translates the current source text immediately (Translate button).
    func translateNow() async {
        let trimmed = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            translation = ""
            detectedLanguage = nil
            errorMessage = nil
            return
        }
        if sourceLanguage == nil {
            detectedLanguage = service.detectLanguage(for: sourceText)
        }
        // Same-language edge case: translating a language into itself fails in
        // the engine, so pick a fallback target that differs from the source.
        // The @Published targetLanguage makes the UI dropdown follow the switch.
        let resolvedSource = sourceLanguage ?? detectedLanguage
        if let resolvedSource, resolvedSource == targetLanguage {
            targetLanguage = Self.fallbackTarget(for: resolvedSource)
        }
        isTranslating = true
        errorMessage = nil
        defer { isTranslating = false }
        do {
            translation = try await service.translate(text: sourceText, from: sourceLanguage, to: targetLanguage)
        } catch {
            translation = ""
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Picks a target language different from `source` when source == target:
    /// (1) the preferred target language (German by default; configurable in M3),
    /// (2) English, (3) the first supported language that differs from source.
    static func fallbackTarget(for source: SupportedLanguage) -> SupportedLanguage {
        let preferred = SupportedLanguage.german
        if preferred != source { return preferred }
        if .english != source { return .english }
        return SupportedLanguage.all.first { $0 != source }!
    }

    /// Translates automatically once the user has stopped typing for a moment.
    private func scheduleAutoTranslate() {
        guard !sourceText.isEmpty else { return }
        debouncer.schedule { [weak self] in
            Task { await self?.translateNow() }
        }
    }
}
