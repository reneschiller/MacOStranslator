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
    @Published var targetLanguage: SupportedLanguage {
        didSet {
            // Issue #11: changing the target language (window dropdown, or the
            // preferred target in Preferences while the window is open)
            // re-translates the current source text immediately — cancel any
            // pending debounced auto-translate first (same pattern the swap
            // button uses). An empty source box is left alone (issue #1). The
            // same-language info state of issue #10 is handled inside
            // translateNow() (no engine call, no history entry there).
            guard !suppressTargetChangeTranslation, !sourceText.isEmpty else { return }
            debouncer.cancel()
            Task { await translateNow() }
        }
    }
    @Published var detectedLanguage: SupportedLanguage? = nil
    @Published var isTranslating: Bool = false
    @Published var errorMessage: String? = nil
    /// M6: the mapped user-facing error state (unsupported language, missing
    /// model, …); `errorMessage` carries its plain-language text.
    @Published var errorState: UserFacingError? = nil
    /// Issue #10: true when source and target language are the same (fixed or
    /// auto-detected) — the offline pane then shows a calm info state instead
    /// of calling the translation engine.
    @Published var sameLanguageInfo: Bool = false
    /// M6: incremented after a shortcut-triggered translation so the window can
    /// select the result text (preselected for copying / pasting).
    @Published var selectResultSignal: Int = 0
    /// M6: true briefly after the Copy button put the result on the clipboard.
    @Published var copyConfirmation: Bool = false
    /// M6: whether the Accessibility permission for the global shortcut is
    /// granted; re-checked periodically so the hint appears/disappears live.
    @Published var accessibilityGranted: Bool = true
    /// M7: the most recent translations (newest first), shown in the History sheet.
    @Published var historyEntries: [HistoryEntry] = []
    /// M7: whether the History sheet is open.
    @Published var showsHistory: Bool = false

    /// The persisted preferences (M3). The window starts from these values and
    /// follows changes made in the Preferences window; the dropdowns in the
    /// window itself are session choices and do not overwrite the stored
    /// preference (the stored preferred target is what the shortcut flow uses).
    let preferences: Preferences
    private let service: TranslationService
    private let debouncer: Debouncer
    /// Receives text captured by the global shortcut (M5).
    private let triggeredText: TriggeredTextStore
    /// M6: writes the translation to the clipboard (Copy button).
    private let clipboard: ClipboardWriting
    /// M6: checks the Accessibility permission (injected so tests can stub it).
    private let isAccessibilityGranted: @Sendable () -> Bool
    /// M7: the in-app history store (injected so tests can use a mock).
    private let history: HistoryStoring
    /// M7: while restoring a history entry, its re-translation must not be
    /// recorded as a new history entry.
    private var suppressHistoryRecording = false
    /// Issue #11: while the app itself changes the target language as part of a
    /// larger flow (shortcut trigger, swap, history restore) that performs its
    /// own immediate translation, the target-change re-translation is skipped.
    private var suppressTargetChangeTranslation = false
    private var permissionTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    init(service: TranslationService, preferences: Preferences = .shared, debouncer: Debouncer = Debouncer(), triggeredText: TriggeredTextStore = .shared, clipboard: ClipboardWriting = SystemClipboardWriter(), isAccessibilityGranted: @Sendable @escaping () -> Bool = { true }, history: HistoryStoring = NullHistoryStore()) {
        self.service = service
        self.preferences = preferences
        self.debouncer = debouncer
        self.triggeredText = triggeredText
        self.clipboard = clipboard
        self.isAccessibilityGranted = isAccessibilityGranted
        self.history = history
        self.accessibilityGranted = isAccessibilityGranted()
        // M7: start with the stored history (newest first).
        self.historyEntries = history.recent(limit: SwiftDataHistoryStore.maxEntries)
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
        // Keep the permission hint in the window up to date (same cadence as the
        // menu-bar permission poll in the AppDelegate). Created last so the
        // closure can safely capture self after all properties are initialized.
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if let granted = self?.isAccessibilityGranted() {
                    self?.accessibilityGranted = granted
                }
            }
        }
    }

    /// Fills the source box with text captured by the global shortcut and
    /// translates it immediately into the preferred target language (M5, Flow A).
    func applyTriggeredText(_ text: String) async {
        // The shortcut flow always uses the stored preferences — auto-detect
        // (or the fixed source) and the preferred target — not whatever the
        // window's session dropdowns happened to show.
        suppressTargetChangeTranslation = true
        sourceLanguage = preferences.effectiveSourceLanguage
        targetLanguage = preferences.preferredTargetLanguage
        suppressTargetChangeTranslation = false
        sourceText = text
        debouncer.cancel() // the immediate translation below replaces the debounced one
        await translateNow()
        // M6: preselect the result so it can be copied/pasted immediately.
        if !translation.isEmpty {
            selectResultSignal += 1
        }
    }

    /// M6: number of characters in the source box, shown in its footer.
    var characterCount: Int { sourceText.count }

    /// Issue #10: the calm info text shown in the offline pane when source and
    /// target language are the same — an info state, not an error.
    static let sameLanguageInfoMessage = "Source and target language are the same — nothing to translate offline."

    /// M6: true when the Accessibility permission is missing — the window shows
    /// a hint banner (manual translation still works).
    var showsPermissionHint: Bool { !accessibilityGranted }

    /// M7 owner request: Clear button — empties the source box and clears the
    /// translation, detected language, and any error with it. Empty text never
    /// reaches the translation service.
    func clearSource() {
        debouncer.cancel() // drop any pending auto-translate
        sourceText = ""
        translation = ""
        detectedLanguage = nil
        errorMessage = nil
        errorState = nil
        sameLanguageInfo = false
        copyConfirmation = false
    }

    /// M6: Copy button — puts the current translation on the clipboard.
    func copyTranslation() {
        guard !translation.isEmpty else { return }
        clipboard.setText(translation)
        copyConfirmation = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            await MainActor.run { self?.copyConfirmation = false }
        }
    }

    /// M6 acceptance: switch the source dropdown back to "Detect language"
    /// (auto-detect) after a swap or manual selection made it a fixed language.
    /// Auto-detect remains the default mode.
    func enableAutoDetect() {
        sourceLanguage = nil
    }

    /// Issue #14: the small switch button next to the target-language dropdown
    /// — toggles the target between the two preferred languages (current =
    /// first → second, current = second → first, current = neither → first).
    /// Assigning `targetLanguage` re-translates the current source text
    /// immediately (issue #11 didSet); if the new target equals the source
    /// language, the issue-#10 info state shows instead — that IS the
    /// optimization mode, and the AI pane optimizes when configured.
    func togglePreferredTargetLanguage() {
        targetLanguage = Self.toggledPreferredTarget(current: targetLanguage,
                                                     first: preferences.preferredTargetLanguage,
                                                     second: preferences.secondPreferredTargetLanguage)
    }

    /// Issue #14: the pure toggle rule — current = first preferred → second;
    /// anything else (current = second, or current = neither) → first.
    /// `nonisolated` because it touches no instance state, so the unit tests
    /// can call it from any context.
    nonisolated static func toggledPreferredTarget(current: SupportedLanguage, first: SupportedLanguage, second: SupportedLanguage) -> SupportedLanguage {
        current == first ? second : first
    }

    /// M6: swap button — exchanges source and target language. The current
    /// translation becomes the new source text and is translated right away
    /// (DeepL-style). When the source is set to auto-detect, the detected
    /// language is used; if nothing was detected yet, the previous target is
    /// kept as the new target. Issue #10: swapping two identical languages is
    /// a no-op (the same language is now allowed on both sides).
    func swapLanguages() async {
        let previousTarget = targetLanguage
        let newTarget = sourceLanguage ?? detectedLanguage ?? previousTarget
        suppressTargetChangeTranslation = true
        sourceLanguage = previousTarget
        targetLanguage = newTarget
        suppressTargetChangeTranslation = false
        guard !translation.isEmpty else { return }
        sourceText = translation
        translation = ""
        errorMessage = nil
        errorState = nil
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
            errorState = nil
            sameLanguageInfo = false
            return
        }
        if sourceLanguage == nil {
            detectedLanguage = service.detectLanguage(for: sourceText)
        }
        // Issue #10: when source and target language are the same (fixed or
        // auto-detected), there is nothing to translate offline — show a calm
        // info state instead. No request is sent to the engine and nothing is
        // recorded in the history. The target language is NOT switched
        // silently anymore.
        let resolvedSource = sourceLanguage ?? detectedLanguage
        if let resolvedSource, resolvedSource == targetLanguage {
            translation = ""
            errorMessage = nil
            errorState = nil
            sameLanguageInfo = true
            return
        }
        sameLanguageInfo = false
        isTranslating = true
        errorMessage = nil
        errorState = nil
        copyConfirmation = false
        defer { isTranslating = false }
        do {
            translation = try await service.translate(text: sourceText, from: sourceLanguage, to: targetLanguage)
            // M7: every successful translation goes into the in-app history.
            if !suppressHistoryRecording, !translation.isEmpty {
                recordHistory()
            }
        } catch {
            translation = ""
            // M6: map the low-level error to a user-facing state (unsupported
            // language, missing model, …) and show its plain-language text.
            errorState = ErrorStateMapper.map(error)
            errorMessage = errorState?.message
        }
    }

    /// Translates automatically once the user has stopped typing for a moment.
    /// When the source becomes empty, the destination is cleared immediately
    /// (issue #1) and any pending auto-translate is cancelled.
    private func scheduleAutoTranslate() {
        guard !sourceText.isEmpty else {
            debouncer.cancel()
            translation = ""
            detectedLanguage = nil
            errorMessage = nil
            errorState = nil
            sameLanguageInfo = false
            return
        }
        debouncer.schedule { [weak self] in
            Task { await self?.translateNow() }
        }
    }

    // MARK: - M7: history

    /// Stores the current successful translation in the history (last 20 kept)
    /// and refreshes the published list shown in the History sheet.
    private func recordHistory() {
        let entry = HistoryEntry(
            id: UUID(),
            sourceText: sourceText,
            translation: translation,
            sourceLanguageCode: (sourceLanguage ?? detectedLanguage)?.code,
            targetLanguageCode: targetLanguage.code,
            timestamp: Date()
        )
        history.add(entry)
        historyEntries = history.recent(limit: SwiftDataHistoryStore.maxEntries)
    }

    /// M7: clicking a history entry puts its source text back into the source
    /// box, restores the languages, and translates it again. The restore is
    /// not recorded as a new history entry.
    func restoreFromHistory(_ entry: HistoryEntry) async {
        suppressTargetChangeTranslation = true
        sourceLanguage = entry.sourceLanguageCode.flatMap { SupportedLanguage.with(code: $0) }
        if let target = SupportedLanguage.with(code: entry.targetLanguageCode) {
            targetLanguage = target
        }
        suppressTargetChangeTranslation = false
        suppressHistoryRecording = true
        sourceText = entry.sourceText
        debouncer.cancel() // the immediate translation below replaces the debounced one
        await translateNow()
        suppressHistoryRecording = false
    }

    /// M7: deletes the whole in-app history.
    func clearHistory() {
        history.clear()
        historyEntries = []
    }
}
