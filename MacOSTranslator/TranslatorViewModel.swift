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
        // Same-language edge case: translating German into German (or whatever
        // source == target) fails in the engine, so fall back to English as the
        // target. The @Published targetLanguage makes the UI dropdown follow.
        let resolvedSource = sourceLanguage ?? detectedLanguage
        if let resolvedSource, resolvedSource == targetLanguage {
            targetLanguage = .english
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

    /// Translates automatically once the user has stopped typing for a moment.
    private func scheduleAutoTranslate() {
        guard !sourceText.isEmpty else { return }
        debouncer.schedule { [weak self] in
            Task { await self?.translateNow() }
        }
    }
}
