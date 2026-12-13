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
    @Published var targetLanguage: SupportedLanguage
    @Published var detectedLanguage: SupportedLanguage? = nil
    @Published var isTranslating: Bool = false
    @Published var errorMessage: String? = nil

    /// The persisted preferences (M3). The window starts from these values and
    /// follows changes made in the Preferences window; the dropdowns in the
    /// window itself are session choices and do not overwrite the stored
    /// preference (the stored preferred target is what the shortcut flow uses).
    let preferences: Preferences
    private let service: TranslationService
    private let debouncer: Debouncer
    /// Receives text captured by the global shortcut (M5).
    private let triggeredText: TriggeredTextStore
    private var cancellables = Set<AnyCancellable>()

    init(service: TranslationService, preferences: Preferences = .shared, debouncer: Debouncer = Debouncer(), triggeredText: TriggeredTextStore = .shared) {
        self.service = service
        self.preferences = preferences
        self.debouncer = debouncer
        self.triggeredText = triggeredText
        _sourceLanguage = Published(initialValue: preferences.effectiveSourceLanguage)
        _targetLanguage = Published(initialValue: preferences.preferredTargetLanguage)
        // Follow changes made in the Preferences window while this window is open.
        // The sinks use the emitted (new) values, not re-reads of the properties:
        // @Published emits before the property itself updates.
        preferences.$preferredTargetLanguage
            .sink { [weak self] language in
                if self?.targetLanguage != language { self?.targetLanguage = language }
            }
            .store(in: &cancellables)
        preferences.$sourceLanguageMode
            .combineLatest(preferences.$fixedSourceLanguage)
            .sink { [weak self] mode, fixed in
                // Fixed mode: the fixed language. Auto-detect: "Detect language" (nil).
                let effective: SupportedLanguage? = mode == .fixed ? fixed : nil
                if self?.sourceLanguage != effective { self?.sourceLanguage = effective }
            }
            .store(in: &cancellables)
        // M5: text captured by the global shortcut lands in the source box and
        // is translated immediately. The CurrentValueSubject replays the pending
        // value, so a window opened only after the trigger still gets it.
        triggeredText.pendingText
            .compactMap { $0 }
            .sink { [weak self] text in
                Task {
                    await self?.applyTriggeredText(text)
                    // Consume the text so a window reopened later starts clean.
                    self?.triggeredText.pendingText.send(nil)
                }
            }
            .store(in: &cancellables)
    }

    /// Fills the source box with text captured by the global shortcut and
    /// translates it immediately into the preferred target language (M5, Flow A).
    func applyTriggeredText(_ text: String) async {
        // The shortcut flow always uses the stored preferences — auto-detect
        // (or the fixed source) and the preferred target — not whatever the
        // window's session dropdowns happened to show.
        sourceLanguage = preferences.effectiveSourceLanguage
        targetLanguage = preferences.preferredTargetLanguage
        sourceText = text
        debouncer.cancel() // the immediate translation below replaces the debounced one
        await translateNow()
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
            targetLanguage = fallbackTarget(for: resolvedSource)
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
    /// (1) the configured fallback language (English by default),
    /// (2) the preferred target language, (3) the first supported language
    /// that differs from source.
    func fallbackTarget(for source: SupportedLanguage) -> SupportedLanguage {
        let fallback = preferences.fallbackLanguage
        if fallback != source { return fallback }
        let preferred = preferences.preferredTargetLanguage
        if preferred != source { return preferred }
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
