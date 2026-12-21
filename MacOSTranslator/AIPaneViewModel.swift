import Foundation
import Combine
import CoreGraphics

/// Issue #8 (sub-issue of parent #5): the view model behind the optional third
/// (AI) pane of the translator window. This file is deliberately free of
/// SwiftUI and Sparkle and is compiled into both the app and the test target,
/// so the unit tests exercise it with a mock AI service and never touch the
/// network or the real Keychain.
///
/// The pane is only ever shown when an AI provider is configured (an API key
/// exists in the Keychain — see issue #6) AND the user's show/hide toggle is
/// on. The built-in Apple translation is a completely separate code path
/// (TranslatorViewModel) and is unaffected by anything that happens here.

// MARK: - Layout constants

/// Default window widths: two panes (~700 pt) or three panes (~1050 pt).
enum AIPaneLayout {
    static let twoPaneWidth: CGFloat = 700
    static let threePaneWidth: CGFloat = 1050

    /// The default window width for the current pane state.
    static func width(paneVisible: Bool) -> CGFloat {
        paneVisible ? threePaneWidth : twoPaneWidth
    }
}

// MARK: - Display model

/// What the AI service answers, mapped to labeled, copyable display sections.
enum AIPaneCopyTarget: Equatable, Sendable {
    case casual
    case professional
    case alternative(Int)
}

/// One labeled, selectable section of the AI pane (a "Casual"/"Professional"
/// block in sentence mode, or one alternative row in word mode).
struct AIPaneDisplaySection: Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let text: String
    /// The usage note of a word-mode alternative (register, context, nuance).
    let usage: String?
    let copyTarget: AIPaneCopyTarget

    /// Issue #9: true for a word-mode alternative row (not a Casual/Professional section).
    var isWordAlternative: Bool {
        if case .alternative = copyTarget { return true }
        return false
    }

    /// Issue #9: a word-mode alternative renders as one compact inline line,
    /// e.g. "1. Done — general" (number, translation, usage note on the same line).
    var inlineLine: String {
        var line = "\(label) \(text)"
        if let usage, !usage.isEmpty {
            line += " — \(usage)"
        }
        return line
    }
}

// MARK: - Settings-backed service

/// An `AITranslationServing` that reads the provider settings at request time,
/// so changing the provider, base URL, model, or stored key in Preferences
/// applies to the next request without rebuilding anything. The app's default
/// service is this adapter wrapped in the debounced service (issue #7).
///
/// The settings model is main-actor isolated and this service is only ever
/// called on the main queue in the app, so the reads use `assumeIsolated`.
final class SettingsBackedAITranslationService: AITranslationServing, @unchecked Sendable {
    private let settings: AIProviderSettings
    private let lock = NSLock()
    private var current: (any AITranslationServing)?

    init(settings: AIProviderSettings) {
        self.settings = settings
    }

    func translate(text: String,
                   from sourceLanguage: String?,
                   to targetLanguage: String,
                   completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void) {
        let base = MainActor.assumeIsolated { settings.effectiveBaseURL }
            ?? URL(string: AIProviderPreset.defaultPreset.baseURL!)!
        let model = MainActor.assumeIsolated { settings.model }
        let service = URLSessionAITranslationService(baseURL: base, model: model)
        lock.lock()
        current = service
        lock.unlock()
        service.translate(text: text, from: sourceLanguage, to: targetLanguage, completion: completion)
    }

    func cancelInFlight() {
        lock.lock()
        let service = current
        current = nil
        lock.unlock()
        service?.cancelInFlight()
    }
}

// MARK: - The pane's view model

/// Drives the third (AI) pane: holds the latest AI answer (or error), asks
/// the AI service whenever the source text or the languages change, and never
/// blocks the Apple panes — they update independently and immediately.
@MainActor
final class AIPaneViewModel: ObservableObject {
    /// The latest successful AI answer, or nil.
    @Published private(set) var result: AITranslationResult?
    /// True while an AI request is pending (the pane shows a spinner).
    @Published private(set) var isLoading = false
    /// The plain-language error from the service layer, shown in the pane.
    @Published private(set) var errorMessage: String?
    /// Which section's Copy button just copied (briefly shows "Copied").
    @Published private(set) var copiedTarget: AIPaneCopyTarget?

    let aiSettings: AIProviderSettings
    let preferences: Preferences
    private let service: any AITranslationServing
    private let clipboard: ClipboardWriting
    /// Incremented on every new request; a late answer for an older request
    /// is dropped, so the pane never shows a stale result.
    private var generation = 0
    /// The last inputs, so toggling the pane back on can re-request them.
    private var lastSourceText = ""
    private var lastSourceLanguage: SupportedLanguage?
    private var lastTargetLanguage: SupportedLanguage = .english

    init(aiSettings: AIProviderSettings = .shared,
         preferences: Preferences = .shared,
         clipboard: ClipboardWriting = SystemClipboardWriter(),
         service: (any AITranslationServing)? = nil) {
        self.aiSettings = aiSettings
        self.preferences = preferences
        self.clipboard = clipboard
        self.service = service ?? DebouncedAITranslationService(
            service: SettingsBackedAITranslationService(settings: aiSettings)
        )
    }

    /// The feature counts as configured only when a key exists in the Keychain.
    var isConfigured: Bool { aiSettings.isConfigured }

    /// The pane is shown only when configured AND the user's toggle is on.
    var showsPane: Bool { isConfigured && preferences.aiPaneVisible }

    /// The provider's display name (header + privacy line), e.g. "Mistral".
    var providerName: String { aiSettings.preset.displayName }

    /// The selected model (header), may be empty.
    var modelName: String { aiSettings.model }

    /// The privacy line under the third pane, in plain language.
    static func privacyLine(provider: String) -> String {
        "Sent to \(provider) — not offline."
    }

    /// The header line of the pane: provider + selected model.
    var headerLine: String {
        modelName.isEmpty ? providerName : "\(providerName) · \(modelName)"
    }

    /// Issue #10: true when the source and target language are the same — the
    /// AI then optimizes the text in that language instead of translating it.
    var isSameLanguage: Bool {
        guard let source = lastSourceLanguage else { return false }
        return source == lastTargetLanguage
    }

    /// Issue #10: the mode indicator shown in the pane's header row, e.g.
    /// "EN → EN · optimize" when optimizing, "DE → EN" when translating.
    var modeIndicator: String {
        let sourceCode = (lastSourceLanguage?.code ?? "auto").uppercased()
        let targetCode = lastTargetLanguage.code.uppercased()
        var line = "\(sourceCode) → \(targetCode)"
        if isSameLanguage { line += " · optimize" }
        return line
    }

    /// The current answer mapped to labeled, copyable display sections.
    var sections: [AIPaneDisplaySection] {
        switch result {
        case .sentence(let casual, let professional):
            return [
                AIPaneDisplaySection(id: "casual", label: "Casual", text: casual, usage: nil, copyTarget: .casual),
                AIPaneDisplaySection(id: "professional", label: "Professional", text: professional, usage: nil, copyTarget: .professional),
            ]
        case .wordAlternatives(let alternatives):
            return alternatives.enumerated().map { index, alternative in
                AIPaneDisplaySection(
                    id: "alternative-\(index)",
                    label: "\(index + 1).",
                    text: alternative.translation,
                    usage: alternative.usage.isEmpty ? nil : alternative.usage,
                    copyTarget: .alternative(index)
                )
            }
        case nil:
            return []
        }
    }

    /// The show/hide toggle of the pane (persisted in Preferences). Turning
    /// the pane back on re-requests the current text.
    func togglePane() {
        preferences.aiPaneVisible.toggle()
        if showsPane {
            update(sourceText: lastSourceText, sourceLanguage: lastSourceLanguage, targetLanguage: lastTargetLanguage)
        } else {
            generation += 1
            service.cancelInFlight()
            isLoading = false
        }
    }

    /// Pushes the current inputs into the pane. Called whenever the source
    /// text, a language, or the configured state changes. Does nothing while
    /// the pane is hidden (no requests are sent for a hidden pane).
    func update(sourceText: String, sourceLanguage: SupportedLanguage?, targetLanguage: SupportedLanguage) {
        lastSourceText = sourceText
        lastSourceLanguage = sourceLanguage
        lastTargetLanguage = targetLanguage
        guard showsPane else { return }
        request(text: sourceText, source: sourceLanguage, target: targetLanguage)
    }

    private func request(text: String, source: SupportedLanguage?, target: SupportedLanguage) {
        generation += 1
        let generation = self.generation
        service.cancelInFlight()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            // Empty source: clear the pane immediately and send nothing.
            result = nil
            errorMessage = nil
            isLoading = false
            return
        }
        isLoading = true
        errorMessage = nil
        service.translate(text: text, from: source?.name, to: target.name) { [weak self] outcome in
            Task { @MainActor in
                guard let self, generation == self.generation else { return }
                self.isLoading = false
                switch outcome {
                case .success(let result):
                    self.result = result
                    self.errorMessage = nil
                case .failure(let error):
                    self.result = nil
                    self.errorMessage = error.errorDescription ?? "AI translation failed. Please try again."
                }
            }
        }
    }

    /// The text a copy target refers to, or nil when there is nothing to copy.
    func text(for target: AIPaneCopyTarget) -> String? {
        switch (target, result) {
        case (.casual, .sentence(let casual, _)): return casual
        case (.professional, .sentence(_, let professional)): return professional
        case (.alternative(let index), .wordAlternatives(let alternatives)):
            return alternatives.indices.contains(index) ? alternatives[index].translation : nil
        default: return nil
        }
    }

    /// Copies a section of the AI answer to the clipboard (Copy button).
    func copy(_ target: AIPaneCopyTarget) {
        guard let text = text(for: target), !text.isEmpty else { return }
        clipboard.setText(text)
        copiedTarget = target
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { self?.copiedTarget = nil }
        }
    }
}
