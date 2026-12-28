import XCTest
import Combine
import SwiftData
import AppKit

/// Unit tests for the app.
///
/// The files under test (SupportedLanguage, TranslationService, Debouncer,
/// TranslatorViewModel, TranslatorState, Preferences, ShortcutChord,
/// DoublePressDetector, ShortcutRecorder, GlobalShortcutMonitor,
/// ClipboardCapture) are compiled directly into this test target, so no app
/// host or import of the app module is needed. The real Translation framework
/// and the real pasteboard are replaced by `MockTranslationService` and
/// `MockClipboard`.

/// Stand-in for the real on-device translation engine: returns a canned
/// result and records every call so tests can verify what was requested.
final class MockTranslationService: TranslationService, @unchecked Sendable {
    var result = "Mock translation"
    var detected: SupportedLanguage?
    var error: Error?
    private(set) var calls: [(text: String, source: SupportedLanguage?, target: SupportedLanguage)] = []

    func translate(text: String, from source: SupportedLanguage?, to target: SupportedLanguage) async throws -> String {
        calls.append((text, source, target))
        if let error { throw error }
        return result
    }

    func detectLanguage(for text: String) -> SupportedLanguage? {
        detected
    }
}

/// Stand-in for the real pasteboard (M5): tests move the change count by
/// hand to simulate a copy/cut performed by another app.
final class MockClipboard: ClipboardCapturing, @unchecked Sendable {
    private(set) var changeCount: Int = 0
    var text: String?

    func currentText() -> String? { text }

    /// Simulates a copy (or cut) in another app: new content, change count moves.
    func copy(_ newText: String?) {
        text = newText
        changeCount += 1
    }
}

/// Stand-in for the real clipboard writer (M6, Copy button): records every
/// text that would have been copied.
final class MockClipboardWriter: ClipboardWriting, @unchecked Sendable {
    private(set) var copied: [String] = []

    func setText(_ text: String) {
        copied.append(text)
    }
}

/// Stand-in for the real SwiftData history (M7): an in-memory array that
/// mirrors the real store's behavior (newest first, capped at 20).
@MainActor
final class MockHistoryStore: HistoryStoring {
    private(set) var entries: [HistoryEntry] = []

    func add(_ entry: HistoryEntry) {
        entries.append(entry)
        if entries.count > SwiftDataHistoryStore.maxEntries {
            entries.removeFirst(entries.count - SwiftDataHistoryStore.maxEntries)
        }
    }

    func recent(limit: Int) -> [HistoryEntry] {
        Array(entries.sorted { $0.timestamp > $1.timestamp }.prefix(max(0, limit)))
    }

    func clear() {
        entries.removeAll()
    }
}

/// A real SwiftData history store backed by an in-memory database, so the
/// tests exercise the actual persistence/trim logic without touching disk.
@MainActor
func makeInMemoryHistoryStore() throws -> SwiftDataHistoryStore {
    let schema = Schema([TranslationHistoryItem.self])
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    )
    // The store keeps the container alive; without that, inserts crash.
    return SwiftDataHistoryStore(container: container)
}

/// Creates a Preferences instance backed by a throwaway UserDefaults suite,
/// so tests never read from or write to the real standard defaults.
@MainActor
func makeTestPreferences() -> Preferences {
    Preferences(defaults: UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!)
}

final class MacOSTranslatorTests: XCTestCase {

    // MARK: - M1 skeleton

    func testInitialStateHasTwoEmptyPanes() {
        let state = TranslatorState()
        XCTAssertEqual(state.sourceText, "")
        XCTAssertEqual(state.translation, "")
    }

    func testPanesAreIndependent() {
        var state = TranslatorState()
        state.sourceText = "Hello"
        XCTAssertEqual(state.sourceText, "Hello")
        XCTAssertEqual(state.translation, "", "Editing the source pane must not touch the translation pane")
    }

    // MARK: - M2: supported language list

    func testSupportedLanguagesContainCoreOnDeviceLanguages() {
        let codes = SupportedLanguage.all.map(\.code)
        let expected = ["de", "en", "fr", "es", "it", "nl", "pl", "ru", "pt", "tr",
                        "ar", "hi", "id", "ja", "ko", "zh-Hans", "th", "uk", "vi"]
        for code in expected {
            XCTAssertTrue(codes.contains(code), "Supported language list is missing \(code)")
        }
    }

    func testSupportedLanguagesAreUniqueAndNamed() {
        let codes = SupportedLanguage.all.map(\.code)
        XCTAssertEqual(codes.count, Set(codes).count, "Language codes must be unique")
        XCTAssertTrue(SupportedLanguage.all.allSatisfy { !$0.name.isEmpty }, "Every language needs a display name")
    }

    func testLanguageLookupByCode() {
        XCTAssertEqual(SupportedLanguage.with(code: "de")?.name, "German")
        XCTAssertEqual(SupportedLanguage.with(code: "en")?.name, "English")
        XCTAssertNil(SupportedLanguage.with(code: "xx"), "Unknown codes must not resolve to a language")
    }

    // MARK: - M2: mock translation service

    func testMockServiceReturnsCannedTranslationAndRecordsCall() async throws {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        let result = try await mock.translate(text: "Hello world", from: nil, to: .init(code: "de", name: "German"))
        XCTAssertEqual(result, "Hallo Welt")
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].text, "Hello world")
        XCTAssertNil(mock.calls[0].source, "nil source means auto-detect")
        XCTAssertEqual(mock.calls[0].target.code, "de")
    }

    func testMockServiceCanThrow() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.modelUnavailable
        do {
            _ = try await mock.translate(text: "Hello", from: nil, to: .init(code: "de", name: "German"))
            XCTFail("Expected the mock to throw")
        } catch let error as TranslationError {
            XCTAssertEqual(error, .modelUnavailable)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    // MARK: - M2: view model with mock service

    @MainActor
    func testTranslateNowFillsTranslationAndDetectedLanguage() async {
        let mock = MockTranslationService()
        mock.result = "Bonjour le monde"
        mock.detected = .init(code: "en", name: "English")
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german // detected English != target German, so a real translation happens
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "Bonjour le monde")
        XCTAssertEqual(viewModel.detectedLanguage?.code, "en", "Auto-detect should report the detected source language")
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testTranslateNowWithEmptyTextClearsTranslationWithoutCallingService() async {
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 0, "Empty text must not reach the translation service")
    }

    @MainActor
    func testTranslateNowSurfacesServiceError() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.translationFailed
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceText = "Hello"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertNotNil(viewModel.errorMessage)
    }

    // MARK: - Issue #10: same source and target language — offline info state

    @MainActor
    func testSameLanguageAutoDetectShowsInfoStateWithoutEngineCall() async {
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german // German text, target German
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.targetLanguage, .german, "Source == target must NOT switch the target anymore")
        XCTAssertTrue(viewModel.sameLanguageInfo, "Source == target must show the info state")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertNil(viewModel.errorMessage, "The info state is not an error")
        XCTAssertNil(viewModel.errorState)
        XCTAssertEqual(mock.calls.count, 0, "No request must be sent to the Apple translation engine")
    }

    @MainActor
    func testSameLanguageManualSelectionShowsInfoStateWithoutEngineCall() async {
        let mock = MockTranslationService()
        mock.result = "Bonjour"
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceLanguage = .german
        viewModel.targetLanguage = .german // manually selected same language
        viewModel.sourceText = "Hallo"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.targetLanguage, .german, "The target must stay as selected")
        XCTAssertTrue(viewModel.sameLanguageInfo)
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 0, "Same language on both sides must not reach the engine")
    }

    @MainActor
    func testSameLanguageInfoStateIsNotRecordedInHistory() async {
        let mock = MockTranslationService()
        mock.detected = .english
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), history: history)
        viewModel.targetLanguage = .english // English text, English target
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertTrue(viewModel.sameLanguageInfo)
        XCTAssertTrue(history.entries.isEmpty, "A same-language info state must not be recorded in the history")
        XCTAssertEqual(mock.calls.count, 0)
    }

    @MainActor
    func testSameLanguageInfoStateClearsWhenLanguagesDifferAgain() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        // Long debounce so no debounced auto-translate interferes with the counts.
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .english
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertTrue(viewModel.sameLanguageInfo)
        viewModel.targetLanguage = .german // different language again — re-translates immediately (issue #11)
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.count < 1 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(viewModel.sameLanguageInfo, "The info state must clear once the languages differ")
        XCTAssertEqual(viewModel.translation, "Hallo Welt")
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].target, .german)
    }

    @MainActor
    func testSameLanguageInfoStateClearsWhenSourceIsEmptied() async {
        let mock = MockTranslationService()
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .english
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertTrue(viewModel.sameLanguageInfo)
        viewModel.sourceText = "" // issue #1 behavior: empty source clears immediately
        XCTAssertFalse(viewModel.sameLanguageInfo, "Emptying the source must clear the info state too")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 0)
    }

    // MARK: - M3: fixed source may equal the target (issue #10)

    @MainActor
    func testPreferencesAllowFixedSourceEqualToTarget() {
        let prefs = makeTestPreferences()
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "fr", name: "French")
        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        XCTAssertEqual(prefs.fixedSourceLanguage, prefs.preferredTargetLanguage,
                       "A fixed source equal to the target must be allowed (issue #10)")
    }

    @MainActor
    func testFixedSourceUnchangedWhenTargetChangesToSomethingElse() {
        let prefs = makeTestPreferences()
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "fr", name: "French")
        prefs.preferredTargetLanguage = SupportedLanguage(code: "es", name: "Spanish")
        XCTAssertEqual(prefs.fixedSourceLanguage.code, "fr", "An unrelated target change must not touch the fixed source")
    }

    @MainActor
    func testDifferentLanguagesKeepTargetUnchanged() async {
        let mock = MockTranslationService()
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.targetLanguage, .german, "Source != target must not change the target")
        XCTAssertEqual(mock.calls[0].target, .german)
    }

    @MainActor
    func testDebouncedAutoTranslateAlsoShowsSameLanguageInfo() async {
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 0.3))
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hallo Welt" // triggers the debounced auto-translate
        let deadline = Date().addingTimeInterval(2.0)
        while !viewModel.sameLanguageInfo && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(viewModel.sameLanguageInfo, "Auto-translate with source == target must show the info state")
        XCTAssertEqual(viewModel.targetLanguage, .german, "The target must not switch silently anymore")
        XCTAssertEqual(mock.calls.count, 0, "No engine call for same-language input")
    }

    // MARK: - Issue #11: changing the target language re-translates the current source

    @MainActor
    func testChangingTargetLanguageRetranslatesSourceWithTheNewTarget() async {
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german // German source, default English target: a real translation
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].target, .english)

        mock.result = "Bonjour le monde"
        let french = SupportedLanguage(code: "fr", name: "French")
        viewModel.targetLanguage = french // must re-translate the current source immediately
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.count < 2 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(mock.calls.count, 2, "Changing the target language must re-translate the current source immediately")
        XCTAssertEqual(mock.calls[1].target, french, "The service must be called with the NEW target language")
        XCTAssertEqual(mock.calls[1].text, "Hallo Welt", "The current source text is the one being re-translated")
        XCTAssertEqual(viewModel.translation, "Bonjour le monde")
        XCTAssertFalse(viewModel.sameLanguageInfo)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testChangingTargetLanguageWithEmptySourceDoesNothing() async {
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .german // empty source box
        viewModel.targetLanguage = SupportedLanguage(code: "fr", name: "French")
        try? await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(mock.calls.count, 0, "An empty source box must not trigger a translation (issue #1 behavior unchanged)")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertFalse(viewModel.sameLanguageInfo)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testChangingTargetLanguageCancelsPendingDebouncedAutoTranslate() async {
        let mock = MockTranslationService()
        mock.result = "Bonjour le monde"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 0.3))
        viewModel.sourceText = "Hello world" // schedules a debounced auto-translate (0.3 s)
        viewModel.targetLanguage = SupportedLanguage(code: "fr", name: "French") // cancels it and translates now
        let deadline = Date().addingTimeInterval(1.0)
        while mock.calls.count < 1 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        try? await Task.sleep(nanoseconds: 500_000_000) // longer than the debounce: the pending one must not fire
        XCTAssertEqual(mock.calls.count, 1, "Only the immediate re-translation may run; the pending debounced one was cancelled")
        XCTAssertEqual(mock.calls[0].target.code, "fr")
    }

    @MainActor
    func testChangingTargetLanguageTwiceQuicklyReflectsTheLastLanguage() async {
        let mock = MockTranslationService()
        mock.result = "translated"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)

        let french = SupportedLanguage(code: "fr", name: "French")
        let spanish = SupportedLanguage(code: "es", name: "Spanish")
        viewModel.targetLanguage = french
        viewModel.targetLanguage = spanish // two quick changes
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.last?.target != spanish && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(mock.calls.last?.target, spanish, "The result must reflect the LAST selected target language")
        XCTAssertFalse(mock.calls.dropFirst().contains { $0.target == .german },
                       "No re-translation may use the old target after the change")
    }

    @MainActor
    func testChangingTargetLanguageToSameAsDetectedSourceShowsInfoStateWithoutEngineCall() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)

        viewModel.targetLanguage = .english // new target == detected source (issue #10 composition)
        let deadline = Date().addingTimeInterval(2.0)
        while !viewModel.sameLanguageInfo && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(viewModel.sameLanguageInfo, "Target == resolved source must show the issue-#10 info state")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 1, "No engine call for the same-language target change")
        XCTAssertNil(viewModel.errorMessage, "The info state is not an error")
        XCTAssertNil(viewModel.errorState)
    }

    @MainActor
    func testChangingTargetLanguageToSameAsFixedSourceShowsInfoStateWithoutEngineCall() async {
        let mock = MockTranslationService()
        mock.result = "Bonjour"
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.sourceLanguage = .german
        viewModel.targetLanguage = .english
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)

        viewModel.targetLanguage = .german // new target == fixed source
        let deadline = Date().addingTimeInterval(2.0)
        while !viewModel.sameLanguageInfo && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertTrue(viewModel.sameLanguageInfo, "Target == fixed source must show the issue-#10 info state")
        XCTAssertEqual(mock.calls.count, 1, "No engine call for the same-language target change")
    }

    @MainActor
    func testSameLanguageInfoStateClearsWhenTargetChangesToADifferentLanguage() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .english // same as detected source: info state
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertTrue(viewModel.sameLanguageInfo)
        XCTAssertEqual(mock.calls.count, 0)

        viewModel.targetLanguage = .german // different again — re-translates immediately (issue #11)
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.count < 1 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertFalse(viewModel.sameLanguageInfo)
        XCTAssertEqual(viewModel.translation, "Hallo Welt")
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].target, .german)
    }

    @MainActor
    func testChangingPreferredTargetInPreferencesRetranslatesTheOpenWindow() async {
        let prefs = makeTestPreferences()
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german // German source with the default English target: a real translation
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].target, .english)

        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French") // Preferences change while the window is open
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.count < 2 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(viewModel.targetLanguage.code, "fr", "The open window must follow the new preferred target")
        XCTAssertEqual(mock.calls.count, 2, "The open window must re-translate on a Preferences target change")
        XCTAssertEqual(mock.calls[1].target.code, "fr", "The service must be called with the NEW preferred target")
    }

    @MainActor
    func testSwapStillTranslatesExactlyOncePerSwap() async {
        // Issue #11: the swap button's own flow must not be doubled by the
        // target-change re-translation.
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(mock.calls.count, 1)
        await viewModel.swapLanguages()
        XCTAssertEqual(mock.calls.count, 2, "A swap performs exactly one re-translation (its own)")
        XCTAssertEqual(mock.calls[1].source, .german)
        XCTAssertEqual(mock.calls[1].target, .english)
    }

    func testTargetLanguageChangeRetranslationIsWiredSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let model = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorViewModel.swift"), encoding: .utf8)
        XCTAssertTrue(model.contains("@Published var targetLanguage: SupportedLanguage {"),
                      "the target language property must exist")
        XCTAssertTrue(model.contains("didSet {"), "the target language must observe changes (issue #11)")
        XCTAssertTrue(model.contains("guard !suppressTargetChangeTranslation, !sourceText.isEmpty else { return }"),
                      "the re-translation must skip an empty source (issue #1) and internal language changes (swap/trigger/history)")
        XCTAssertTrue(model.contains("debouncer.cancel()"),
                      "a pending debounced auto-translate must be cancelled before the immediate re-translation")
        XCTAssertTrue(model.contains("Task { await translateNow() }"),
                      "the re-translation must run immediately through translateNow() (which handles the issue-#10 info state)")
    }

    // MARK: - M2: auto-translate debounce timing

    func testDebouncerRunsActionOnlyOnceForRapidCalls() async {
        let exp = expectation(description: "debounced action ran exactly once")
        exp.expectedFulfillmentCount = 1
        exp.assertForOverFulfill = true
        let debouncer = Debouncer(delay: 0.3)
        debouncer.schedule { exp.fulfill() }
        debouncer.schedule { exp.fulfill() }
        debouncer.schedule { exp.fulfill() }
        await fulfillment(of: [exp], timeout: 2.0)
    }

    func testDebouncerDoesNotFireBeforeDelay() async {
        final class Flag: @unchecked Sendable {
            private var value = false
            private let lock = NSLock()
            func set() { lock.lock(); value = true; lock.unlock() }
            func get() -> Bool { lock.lock(); defer { lock.unlock() }; return value }
        }
        let flag = Flag()
        let debouncer = Debouncer(delay: 0.3)
        debouncer.schedule { flag.set() }
        try? await Task.sleep(nanoseconds: 150_000_000) // 0.15 s < 0.3 s delay
        XCTAssertFalse(flag.get(), "Action must not run before the debounce delay elapsed")
        try? await Task.sleep(nanoseconds: 400_000_000) // now past the delay
        XCTAssertTrue(flag.get(), "Action must run once the debounce delay has elapsed")
    }

    @MainActor
    func testAutoTranslateFiresOnceAfterTypingStops() async {
        let mock = MockTranslationService()
        mock.result = "Auto result"
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 0.3))
        // Simulate rapid typing: three changes within the debounce window.
        viewModel.sourceText = "H"
        viewModel.sourceText = "He"
        viewModel.sourceText = "Hello"
        // Wait until the debounced translation lands (well past the delay).
        let deadline = Date().addingTimeInterval(2.0)
        while viewModel.translation.isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(viewModel.translation, "Auto result", "Auto-translate should fire after typing stops")
        // Give any wrongly-scheduled extra work a chance to run, then verify
        // the three rapid edits collapsed into a single translation call.
        try? await Task.sleep(nanoseconds: 600_000_000)
        XCTAssertEqual(mock.calls.count, 1, "Rapid edits must collapse into one translation, not three")
        XCTAssertEqual(mock.calls[0].text, "Hello", "Only the final text should be translated")
    }

    // MARK: - M3: preference defaults

    @MainActor
    func testPreferenceDefaults() {
        let prefs = makeTestPreferences()
        XCTAssertEqual(prefs.preferredTargetLanguage, .english, "Default target language must be English (owner-specified M6 default)")
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect, "Default source mode must be auto-detect")
        XCTAssertEqual(prefs.fixedSourceLanguage, .english, "Default fixed source language must be English")
        XCTAssertFalse(prefs.launchAtLogin, "Launch at login must default to off")
        XCTAssertNil(prefs.effectiveSourceLanguage, "Auto-detect mode means no fixed source language")
    }

    @MainActor
    func testFixedSourceModeExposesFixedLanguage() {
        let prefs = makeTestPreferences()
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "fr", name: "French")
        XCTAssertEqual(prefs.effectiveSourceLanguage?.code, "fr")
    }

    // MARK: - M3: persistence round-trip

    @MainActor
    func testPreferencesRoundTripThroughUserDefaults() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "es", name: "Spanish")
        prefs.launchAtLogin = true

        // A fresh instance over the same store must see the saved values.
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.preferredTargetLanguage.code, "fr")
        XCTAssertEqual(reloaded.sourceLanguageMode, .fixed)
        XCTAssertEqual(reloaded.fixedSourceLanguage.code, "es")
        XCTAssertTrue(reloaded.launchAtLogin)
    }

    @MainActor
    func testUnknownStoredValuesFallBackToDefaults() {
        let defaults = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        defaults.set("xx", forKey: Preferences.Keys.preferredTargetLanguageCode)
        defaults.set("bogus", forKey: Preferences.Keys.sourceLanguageMode)
        defaults.set("xx", forKey: Preferences.Keys.fixedSourceLanguageCode)
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.preferredTargetLanguage, .english, "Unknown language code must fall back to English")
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect, "Unknown mode must fall back to auto-detect")
        XCTAssertEqual(prefs.fixedSourceLanguage, .english, "Unknown fixed language must fall back to English")
    }

    /// Issue #10: a fallback language value stored by an older version is simply
    /// ignored — the preference no longer exists.
    @MainActor
    func testStoredFallbackValueFromOlderVersionsIsIgnored() {
        let defaults = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        defaults.set("de", forKey: "fallbackLanguageCode")
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.preferredTargetLanguage, .english, "A legacy stored fallback must not affect anything")
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect)
    }

    // MARK: - M3: translator window and preferences stay in sync

    @MainActor
    func testViewModelStartsFromPreferences() {
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "es", name: "Spanish")
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: prefs)
        XCTAssertEqual(viewModel.targetLanguage.code, "fr", "Window target must start at the preferred target language")
        XCTAssertEqual(viewModel.sourceLanguage?.code, "es", "Fixed source mode must start with the fixed language selected")
    }

    @MainActor
    func testViewModelAutoDetectModeStartsWithNoSourceLanguage() {
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: makeTestPreferences())
        XCTAssertNil(viewModel.sourceLanguage)
        XCTAssertEqual(viewModel.targetLanguage, .english)
    }

    @MainActor
    func testWindowDropdownsDoNotOverwriteStoredPreferences() {
        // The stored preferences are what the shortcut flow will use, so the
        // window's own dropdowns are session-only and must not write back.
        let prefs = makeTestPreferences()
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: prefs)
        viewModel.targetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        viewModel.sourceLanguage = SupportedLanguage(code: "it", name: "Italian")
        XCTAssertEqual(prefs.preferredTargetLanguage, .english, "Window target must not overwrite the stored preference")
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect, "Window source must not overwrite the stored mode")
    }

    @MainActor
    func testChangingPreferencesUpdatesOpenWindow() {
        let prefs = makeTestPreferences()
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: prefs)
        prefs.preferredTargetLanguage = SupportedLanguage(code: "nl", name: "Dutch")
        XCTAssertEqual(viewModel.targetLanguage.code, "nl", "Preferences change must update the open window's target")
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "pt", name: "Portuguese")
        XCTAssertEqual(viewModel.sourceLanguage?.code, "pt", "Preferences change must update the open window's source")
    }

    @MainActor
    func testSameLanguageShowsInfoStateRegardlessOfPreferredTarget() async {
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        let mock = MockTranslationService()
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs)
        viewModel.targetLanguage = .english // English source with English target
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.targetLanguage, .english,
                       "Issue #10: the target must NOT silently switch to the preferred target anymore")
        XCTAssertTrue(viewModel.sameLanguageInfo)
        XCTAssertEqual(mock.calls.count, 0, "No engine call for same-language input")
        XCTAssertNil(viewModel.errorMessage)
    }


    // MARK: - M4: shortcut chord model (character-based, layout-safe)

    func testDefaultChordIsCommandC() {
        let chord = ShortcutChord.default
        XCTAssertEqual(chord.key, "C")
        XCTAssertEqual(chord.modifiers, ModifierFlag.command.rawValue)
        XCTAssertEqual(chord.displayString, "⌘C")
        XCTAssertFalse(chord.isDestructive, "Cmd+C only copies, it does not cut")
    }

    func testCommandXChordIsDestructive() {
        let chord = ShortcutChord(key: "X", modifiers: ModifierFlag.command.rawValue)
        XCTAssertTrue(chord.isDestructive, "Cmd+X cuts the selection, so it must be flagged as destructive")
        XCTAssertEqual(chord.displayString, "⌘X")
    }

    func testPlainXWithoutCommandIsNotDestructive() {
        let chord = ShortcutChord(key: "X", modifiers: 0)
        XCTAssertFalse(chord.isDestructive, "Only the Command-based chord cuts")
    }

    func testChordMatchingRequiresKeyAndModifier() {
        let chord = ShortcutChord.default // Cmd+C
        XCTAssertTrue(chord.matches(key: "C", modifiers: ModifierFlag.command.rawValue))
        XCTAssertTrue(chord.matches(key: "c", modifiers: ModifierFlag.command.rawValue),
                      "Matching is case-insensitive")
        XCTAssertTrue(chord.matches(key: "C",
                                   modifiers: ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue),
                     "Extra held modifiers must not break the match")
        XCTAssertFalse(chord.matches(key: "C", modifiers: 0),
                      "Plain C without Command must not match a Cmd+C chord")
        XCTAssertFalse(chord.matches(key: "X", modifiers: ModifierFlag.command.rawValue),
                      "Cmd+X must not match a Cmd+C chord")
        XCTAssertFalse(chord.matches(key: "C", modifiers: ModifierFlag.option.rawValue),
                      "Option+C must not match a Cmd+C chord")
    }

    func testChordDisplayStringShowsModifiers() {
        let chord = ShortcutChord(key: "A", modifiers: ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue)
        XCTAssertEqual(chord.displayString, "⇧⌘A")
    }

    // MARK: - M4: layout-correct recording (owner-reported QWERTZ bug)

    func testRecordedChordUsesTheRealCharacterNotTheHardwareKeyCode() {
        // On German QWERTZ the key labeled Y sits at hardware code 0x06 (the US
        // Z position) and produces the character "y". The chord must record "Y".
        guard let chord = ShortcutChord(recordedCharacter: "y", keyCode: 0x06,
                                        modifierFlags: ModifierFlag.command.rawValue) else {
            return XCTFail("Cmd+Y on QWERTZ must be recordable")
        }
        XCTAssertEqual(chord.key, "Y", "The recorded key must be the typed character, not the hardware code")
        XCTAssertEqual(chord.displayString, "⌘Y")
    }

    func testRecordedKeyPressWithoutCommandIsNotAChord() {
        XCTAssertNil(ShortcutChord(recordedCharacter: "c", keyCode: 0x08, modifierFlags: 0),
                     "A plain key press without Command must not become a chord")
        XCTAssertNil(ShortcutChord(recordedCharacter: "c", keyCode: 0x08, modifierFlags: ModifierFlag.option.rawValue),
                     "Option+C without Command must not become a chord")
    }

    func testRecordedKeyPressWithCommandBecomesChordAndStripsNoiseBits() {
        // Device-specific flag bits (e.g. 1<<23) must not leak into the chord.
        let raw = ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue | (1 << 23)
        guard let chord = ShortcutChord(recordedCharacter: "s", keyCode: 0x01, modifierFlags: raw) else {
            return XCTFail("Cmd+Shift+S must be a recordable chord")
        }
        XCTAssertEqual(chord.key, "S")
        XCTAssertEqual(chord.modifiers, ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue)
        XCTAssertEqual(chord.displayString, "⇧⌘S")
        XCTAssertFalse(chord.isDestructive)
    }

    func testEscapePressIsNotAChord() {
        XCTAssertNil(ShortcutChord(recordedCharacter: "\u{1B}", keyCode: ShortcutChord.escapeKeyCode,
                                  modifierFlags: ModifierFlag.command.rawValue),
                     "Escape cancels recording and must not become a chord")
    }

    func testRecordedCmdXIsFlaggedForTheWarning() {
        guard let chord = ShortcutChord(recordedCharacter: "x", keyCode: 0x07,
                                        modifierFlags: ModifierFlag.command.rawValue) else {
            return XCTFail("Cmd+X must be recordable")
        }
        XCTAssertTrue(chord.isDestructive, "A recorded Cmd+X chord must trigger the cut warning before it is saved")
    }

    func testSpecialKeyFallsBackToSensibleLabel() {
        // Function keys produce private-use characters (0xF700–0xF8FF); the
        // chord falls back to a label based on the hardware code.
        guard let chord = ShortcutChord(recordedCharacter: "\u{F704}", keyCode: 0x63,
                                        modifierFlags: ModifierFlag.command.rawValue) else {
            return XCTFail("Cmd+F5 must be recordable")
        }
        XCTAssertEqual(chord.key, "Key 99", "Non-letter keys get a readable fallback label")
        XCTAssertEqual(chord.displayString, "⌘Key 99")
    }

    // MARK: - M4: double-press state machine

    func testFirstPressPassesThrough() {
        let detector = DoublePressDetector(chord: .default)
        let decision = detector.process(KeyPress(key: "C",
                                                  modifiers: ModifierFlag.command.rawValue,
                                                  timestamp: 1000.0))
        XCTAssertEqual(decision, .passThrough, "The first press must always pass through (normal copy)")
    }

    func testSecondPressWithinWindowIsSwallowedAndTriggers() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.3)), .swallowAndTrigger,
                       "A second press 300 ms later is inside the 500 ms window: swallow + trigger")
    }

    func testPressExactlyAtWindowBoundaryTriggers() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0))
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.5)), .swallowAndTrigger,
                       "Two presses exactly 500 ms apart are within the window")
    }

    func testSecondPressOutsideWindowPassesThroughAndStartsNewPair() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.7)), .passThrough,
                       "700 ms later is outside the window: pass through, and it becomes the new first press")
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.9)), .swallowAndTrigger,
                       "200 ms after the new first press triggers normally")
    }

    func testNonMatchingKeyPassesThroughAndDoesNotDisturbTiming() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0))
        // An unrelated key in between: passes through, must not reset the window.
        XCTAssertEqual(detector.process(KeyPress(key: "A", modifiers: 0, timestamp: 1000.2)), .passThrough)
        // A different chord (Cmd+X) in between: also just passes through.
        XCTAssertEqual(detector.process(KeyPress(key: "X", modifiers: cmd, timestamp: 1000.3)), .passThrough)
        // Still inside the original 500 ms window.
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.4)), .swallowAndTrigger)
    }

    func testLayoutEquivalentKeysMatchConsistently() {
        // The same physical key produces different characters per layout; the
        // detector compares characters, and both recorder and tap normalize.
        let detector = DoublePressDetector(chord: ShortcutChord(key: "Y", modifiers: ModifierFlag.command.rawValue), window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        XCTAssertEqual(detector.process(KeyPress(key: "Y", modifiers: cmd, timestamp: 1000.0)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "y", modifiers: cmd, timestamp: 1000.2)), .swallowAndTrigger,
                       "Lowercase 'y' (as produced by the layout) must match the recorded 'Y'")
        XCTAssertEqual(detector.process(KeyPress(key: "Z", modifiers: cmd, timestamp: 1000.4)), .passThrough,
                       "A different character must not match")
    }

    func testAfterTriggerTheNextPressStartsFresh() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0))
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.2)), .swallowAndTrigger)
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.4)), .passThrough,
                       "After a trigger, the next press is a fresh first press and passes through")
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.6)), .swallowAndTrigger,
                       "...and the press after that triggers again")
    }

    func testDetectorUsesUpdatedChord() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        // Before the change, Cmd+X is not the chord.
        XCTAssertEqual(detector.process(KeyPress(key: "X", modifiers: cmd, timestamp: 1000.0)), .passThrough)
        detector.setChord(ShortcutChord(key: "X", modifiers: cmd))
        // After re-recording to Cmd+X, two presses trigger.
        XCTAssertEqual(detector.process(KeyPress(key: "X", modifiers: cmd, timestamp: 1000.2)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "X", modifiers: cmd, timestamp: 1000.4)), .swallowAndTrigger)
    }

    func testResetForgetsPendingFirstPress() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0))
        detector.reset()
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.1)), .passThrough,
                       "After a reset, a press is a first press again, not a trigger")
    }

    // MARK: - M4: trigger chord preference

    @MainActor
    func testTriggerChordDefaultsToDoubleCmdC() {
        let prefs = makeTestPreferences()
        XCTAssertEqual(prefs.triggerChord, .default)
        XCTAssertEqual(prefs.triggerChord.displayString, "⌘C")
    }

    @MainActor
    func testTriggerChordRoundTripsThroughUserDefaults() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.triggerChord = ShortcutChord(key: "X",
                                             modifiers: ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue)
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.triggerChord.key, "X")
        XCTAssertEqual(reloaded.triggerChord.modifiers, ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue)
        XCTAssertTrue(reloaded.triggerChord.isDestructive)
    }

    @MainActor
    func testUnknownStoredChordFallsBackToDefault() {
        let defaults = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        defaults.set("", forKey: Preferences.Keys.triggerShortcutKey)
        defaults.set(0, forKey: Preferences.Keys.triggerShortcutModifiers)
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.triggerChord, .default, "A missing stored chord must fall back to double Cmd+C")
    }

    // MARK: - M4 (owner-reported fix): record-and-apply, end to end

    @MainActor
    func testRecorderDeliversRecordedChordExactlyOnce() {
        // Regression test for the M4 bug: the recorder cleared its callback
        // before invoking it, so a recorded chord never reached the Preferences.
        let recorder = ShortcutRecorder()
        var received: [ShortcutChord] = []
        recorder.onCapture = { received.append($0) }
        let chord = ShortcutChord(recordedCharacter: "s", keyCode: 0x01, modifierFlags: ModifierFlag.command.rawValue)!
        recorder.accept(chord)
        XCTAssertEqual(received, [chord], "The recorded chord must be delivered to the callback")
        XCTAssertFalse(recorder.isRecording, "Recording must stop after a capture")
        recorder.accept(chord)
        XCTAssertEqual(received.count, 1, "The chord must be delivered exactly once, not twice")
    }

    @MainActor
    func testPreferenceChangeDrivesDetectorThroughTheSameSinkTheAppUses() {
        // This mirrors the AppDelegate wiring: prefs.$triggerChord -> monitor.setChord.
        let prefs = makeTestPreferences()
        let detector = DoublePressDetector(chord: prefs.triggerChord, window: 0.5)
        let cancellable = prefs.$triggerChord.sink { detector.setChord($0) }
        let cmd = ModifierFlag.command.rawValue

        // Record a new chord (what the Preferences window does on capture).
        prefs.triggerChord = ShortcutChord(key: "S", modifiers: cmd | ModifierFlag.shift.rawValue)

        // The OLD chord must no longer trigger...
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.2)), .passThrough,
                       "After re-recording, double Cmd+C must no longer trigger")
        // ...and the NEW chord must trigger.
        let newMods = cmd | ModifierFlag.shift.rawValue
        XCTAssertEqual(detector.process(KeyPress(key: "S", modifiers: newMods, timestamp: 2000.0)), .passThrough)
        XCTAssertEqual(detector.process(KeyPress(key: "S", modifiers: newMods, timestamp: 2000.2)), .swallowAndTrigger,
                       "Double Cmd+Shift+S must trigger after the recorded chord is applied")
        _ = cancellable
    }

    @MainActor
    func testRecordAndApplyPersistsAndDrivesTheMonitorAcrossReload() async {
        // End-to-end at the logic level: record a chord, apply it to the
        // preferences, reload from storage, build a monitor with the reloaded
        // chord (what the app does on next launch) — old chord inert, new
        // chord fires the trigger callback.
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        guard let recorded = ShortcutChord(recordedCharacter: "s", keyCode: 0x01,
                                            modifierFlags: ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue) else {
            return XCTFail("Cmd+Shift+S must be recordable")
        }
        prefs.triggerChord = recorded // what the Preferences window does on capture

        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.triggerChord, recorded, "The recorded chord must persist across a reload")
        XCTAssertEqual(reloaded.triggerChord.displayString, "⇧⌘S")

        final class Counter: @unchecked Sendable {
            private var value = 0
            private let lock = NSLock()
            func increment() { lock.lock(); value += 1; lock.unlock() }
            var count: Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        let counter = Counter()
        let monitor = CGEventTapShortcutMonitor(chord: reloaded.triggerChord, window: 0.5)
        monitor.onTrigger = { counter.increment() }
        let cmd = ModifierFlag.command.rawValue
        let newMods = cmd | ModifierFlag.shift.rawValue

        // Old chord: two presses must NOT trigger.
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 3000.0), .passThrough)
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 3000.2), .passThrough,
                       "The old chord (Cmd+C) must no longer trigger after re-recording")
        // New chord: double press swallows and triggers.
        XCTAssertEqual(monitor.handleKeyPress(key: "S", modifiers: newMods, timestamp: 4000.0), .passThrough)
        XCTAssertEqual(monitor.handleKeyPress(key: "S", modifiers: newMods, timestamp: 4000.2), .swallowAndTrigger,
                       "Double Cmd+Shift+S must trigger after the reloaded chord is applied")

        // The trigger callback fires (dispatched to the main queue).
        let deadline = Date().addingTimeInterval(2.0)
        while counter.count == 0 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(counter.count, 1, "The trigger callback must fire exactly once for the double press")
    }

    @MainActor
    func testMonitorSetChordIsWhatThePreferenceSinkCalls() {
        // The AppDelegate wires prefs.$triggerChord -> monitor.setChord; verify
        // the monitor itself honors it (the exact object the tap uses).
        let monitor = CGEventTapShortcutMonitor(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        monitor.setChord(ShortcutChord(key: "Q", modifiers: cmd))
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.0), .passThrough)
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.1), .passThrough,
                       "Old chord must be inert after setChord")
        XCTAssertEqual(monitor.handleKeyPress(key: "Q", modifiers: cmd, timestamp: 2000.0), .passThrough)
        XCTAssertEqual(monitor.handleKeyPress(key: "Q", modifiers: cmd, timestamp: 2000.1), .swallowAndTrigger,
                       "New chord must trigger after setChord")
    }

    // MARK: - M5: clipboard change detection (mocked pasteboard)

    func testCaptureReturnsNilWhenClipboardDidNotChange() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        detector.noteBaseline()
        XCTAssertNil(detector.captureIfChanged(),
                     "No clipboard change -> no text; the trigger must be silently ignored")
    }

    func testCaptureReturnsCopiedTextWhenClipboardChanged() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        detector.noteBaseline() // the chord's first press passes through
        clipboard.copy("Hello world") // the user's own copy
        XCTAssertEqual(detector.captureIfChanged(), "Hello world")
    }

    func testCaptureConsumesTheChange() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        detector.noteBaseline()
        clipboard.copy("Hello")
        XCTAssertEqual(detector.captureIfChanged(), "Hello")
        XCTAssertNil(detector.captureIfChanged(),
                     "Without a new copy, a later trigger must find no change")
    }

    func testCaptureIgnoresNonTextClipboardContent() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        detector.noteBaseline()
        clipboard.copy(nil) // e.g. an image was copied: the count moves but there is no text
        XCTAssertNil(detector.captureIfChanged(), "Non-text clipboard content must not be captured")
    }

    func testCaptureIgnoresBlankText() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        detector.noteBaseline()
        clipboard.copy("  \n  ")
        XCTAssertNil(detector.captureIfChanged(), "Whitespace-only content must be treated as no capture")
    }

    func testFullTriggerFlowWithAndWithoutSelection() {
        let clipboard = MockClipboard()
        let detector = ClipboardChangeDetector(clipboard: clipboard)
        // With a selection: first press baseline, then the user's copy, then the trigger.
        detector.noteBaseline()
        clipboard.copy("Bonjour")
        XCTAssertEqual(detector.captureIfChanged(), "Bonjour")
        // With nothing selected: the first press copies nothing, so the trigger is ignored.
        detector.noteBaseline()
        XCTAssertNil(detector.captureIfChanged(), "Nothing selected -> clipboard unchanged -> silently ignore")
    }

    // MARK: - M5: first-press baseline hook

    func testDetectorMatchesIdentifiesChordPressesRegardlessOfTiming() {
        let detector = DoublePressDetector(chord: .default, window: 0.5)
        let cmd = ModifierFlag.command.rawValue
        XCTAssertTrue(detector.matches(KeyPress(key: "C", modifiers: cmd, timestamp: 1000.0)))
        XCTAssertFalse(detector.matches(KeyPress(key: "C", modifiers: 0, timestamp: 1000.0)),
                       "Plain C is not the chord")
        XCTAssertFalse(detector.matches(KeyPress(key: "X", modifiers: cmd, timestamp: 1000.0)),
                       "Cmd+X is not the Cmd+C chord")
    }

    @MainActor
    func testMonitorFiresOnFirstPressOnlyForChordPresses() async {
        final class Counter: @unchecked Sendable {
            private var value = 0
            private let lock = NSLock()
            func increment() { lock.lock(); value += 1; lock.unlock() }
            var count: Int { lock.lock(); defer { lock.unlock() }; return value }
        }
        let firstPresses = Counter()
        let triggers = Counter()
        let monitor = CGEventTapShortcutMonitor(chord: .default, window: 0.5)
        monitor.onFirstPress = { firstPresses.increment() }
        monitor.onTrigger = { triggers.increment() }
        let cmd = ModifierFlag.command.rawValue
        // Unrelated key: passes through, no first-press callback.
        XCTAssertEqual(monitor.handleKeyPress(key: "A", modifiers: 0, timestamp: 1000.0), .passThrough)
        // First chord press: passes through and fires onFirstPress.
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.1), .passThrough)
        // Second chord press: swallowed, fires the trigger, no extra first-press.
        XCTAssertEqual(monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.2), .swallowAndTrigger)
        let deadline = Date().addingTimeInterval(2.0)
        while (firstPresses.count != 1 || triggers.count != 1) && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(firstPresses.count, 1, "onFirstPress must fire exactly for the chord's first press")
        XCTAssertEqual(triggers.count, 1)
    }

    @MainActor
    func testEndToEndTriggerCapturesOnlyWhenClipboardChanged() async {
        // The full M5 pipeline at the logic level: monitor -> first-press
        // baseline -> clipboard change -> trigger -> captured text.
        final class Box: @unchecked Sendable {
            private var values: [String?] = []
            private let lock = NSLock()
            func add(_ value: String?) { lock.lock(); values.append(value); lock.unlock() }
            var all: [String?] { lock.lock(); defer { lock.unlock() }; return values }
        }
        let clipboard = MockClipboard()
        let capture = ClipboardChangeDetector(clipboard: clipboard)
        let box = Box()
        let monitor = CGEventTapShortcutMonitor(chord: .default, window: 0.5)
        monitor.onFirstPress = { capture.noteBaseline() }
        monitor.onTrigger = { box.add(capture.captureIfChanged()) }
        let cmd = ModifierFlag.command.rawValue

        // Scenario 1: text selected -> the first press copies -> trigger captures it.
        monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.0)
        try? await Task.sleep(nanoseconds: 50_000_000) // let the baseline dispatch run
        clipboard.copy("Selected text") // the user's own Cmd+C
        monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 1000.2)

        // Scenario 2: nothing selected -> no copy -> trigger silently ignored.
        try? await Task.sleep(nanoseconds: 50_000_000)
        monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 2000.0)
        try? await Task.sleep(nanoseconds: 50_000_000) // let the baseline dispatch run
        monitor.handleKeyPress(key: "C", modifiers: cmd, timestamp: 2000.2)

        let deadline = Date().addingTimeInterval(2.0)
        while box.all.count < 2 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(box.all, ["Selected text", nil],
                       "First trigger captures the copied text; the second (nothing selected) is silently ignored")
    }

    // MARK: - M5: capture pipeline fills the window and translates

    @MainActor
    func testApplyTriggeredTextFillsSourceAndTranslatesIntoPreferredTarget() async {
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        let mock = MockTranslationService()
        mock.result = "Bonjour le monde"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        await viewModel.applyTriggeredText("Hello world")
        XCTAssertEqual(viewModel.sourceText, "Hello world", "Captured text must land in the source box")
        XCTAssertEqual(viewModel.translation, "Bonjour le monde", "It must be translated immediately")
        XCTAssertEqual(mock.calls.count, 1, "The shortcut flow translates exactly once (no debounced duplicate)")
        XCTAssertNil(mock.calls[0].source, "Auto-detect mode passes a nil source")
        XCTAssertEqual(mock.calls[0].target.code, "fr", "Must translate into the preferred target from preferences")
        XCTAssertEqual(viewModel.detectedLanguage, .english)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testApplyTriggeredTextResetsSessionDropdownsToPreferences() async {
        let prefs = makeTestPreferences() // auto-detect, preferred target English
        let mock = MockTranslationService()
        mock.detected = SupportedLanguage(code: "fr", name: "French") // detected != target, so no same-language info state fires
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        // Leftover session choices in an already-open window.
        viewModel.targetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        viewModel.sourceLanguage = SupportedLanguage(code: "it", name: "Italian")
        await viewModel.applyTriggeredText("Hello world")
        XCTAssertEqual(viewModel.targetLanguage, .english, "The trigger must reset the target to the preferred language")
        XCTAssertNil(viewModel.sourceLanguage, "The trigger must reset the source to auto-detect")
        XCTAssertNil(mock.calls[0].source)
        XCTAssertEqual(mock.calls[0].target, .english)
    }

    @MainActor
    func testApplyTriggeredTextUsesFixedSourceFromPreferences() async {
        let prefs = makeTestPreferences()
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "es", name: "Spanish")
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        await viewModel.applyTriggeredText("Hola mundo")
        XCTAssertEqual(viewModel.sourceLanguage?.code, "es")
        XCTAssertEqual(mock.calls[0].source?.code, "es", "Fixed source mode must pass the fixed language to the engine")
        XCTAssertEqual(mock.calls[0].target, .english)
    }

    @MainActor
    func testApplyTriggeredTextWithSameLanguageShowsInfoState() async {
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = .german // target German ...
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german // captured text is German while the target is German
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        await viewModel.applyTriggeredText("Hallo Welt")
        XCTAssertEqual(viewModel.targetLanguage, .german, "Issue #10: the target must stay German (no silent switch)")
        XCTAssertTrue(viewModel.sameLanguageInfo, "Same-language shortcut text must show the info state")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 0, "No engine call for same-language input")
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testTriggeredTextStoreDeliversCapturedTextToTheViewModel() async {
        let store = TriggeredTextStore()
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = .german // detected English != preferred target German
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs,
                                            debouncer: Debouncer(delay: 60), triggeredText: store)
        store.pendingText.send("Hello world") // what the AppDelegate does on a trigger
        let deadline = Date().addingTimeInterval(2.0)
        while (viewModel.translation.isEmpty || store.pendingText.value != nil) && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(viewModel.sourceText, "Hello world")
        XCTAssertEqual(viewModel.translation, "Hallo Welt")
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertNil(store.pendingText.value, "The captured text must be consumed after applying")
    }

    // MARK: - M6: error-state mapping (unsupported language, missing model, missing permission)

    func testErrorStateMappingUnsupportedLanguage() {
        XCTAssertEqual(ErrorStateMapper.map(TranslationError.unsupportedLanguagePair), .unsupportedLanguage)
        XCTAssertFalse(UserFacingError.unsupportedLanguage.message.isEmpty)
    }

    func testErrorStateMappingMissingModel() {
        XCTAssertEqual(ErrorStateMapper.map(TranslationError.modelUnavailable), .missingModel)
        XCTAssertTrue(UserFacingError.missingModel.message.contains("model"),
                      "The missing-model message must mention the language model")
    }

    func testErrorStateMappingMissingPermission() {
        let state = ErrorStateMapper.missingPermission()
        XCTAssertEqual(state, .missingPermission)
        XCTAssertTrue(state.message.contains("Accessibility"),
                      "The missing-permission message must point at the Accessibility permission")
    }

    func testErrorStateMappingGenericErrors() {
        XCTAssertEqual(ErrorStateMapper.map(TranslationError.translationFailed), .generic("Translation failed. Please try again."))
        XCTAssertEqual(ErrorStateMapper.map(TranslationError.emptyText), .generic("Please enter some text to translate."))
        let nsError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Something broke"])
        XCTAssertEqual(ErrorStateMapper.map(nsError), .generic("Something broke"))
    }

    @MainActor
    func testViewModelSurfacesMappedErrorState() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.modelUnavailable
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceText = "Hello"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.errorState, .missingModel, "The view model must expose the mapped error state")
        XCTAssertEqual(viewModel.errorMessage, UserFacingError.missingModel.message)
        // A later successful translation clears the error state.
        mock.error = nil
        mock.result = "Hallo"
        await viewModel.translateNow()
        XCTAssertNil(viewModel.errorState)
        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testMissingPermissionShowsHint() {
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: makeTestPreferences(),
                                            isAccessibilityGranted: { false })
        XCTAssertTrue(viewModel.showsPermissionHint, "Without Accessibility access the window must show the hint")
        let granted = TranslatorViewModel(service: MockTranslationService(), preferences: makeTestPreferences(),
                                          isAccessibilityGranted: { true })
        XCTAssertFalse(granted.showsPermissionHint)
    }

    // MARK: - M6: Copy button

    @MainActor
    func testCopyTranslationWritesResultToClipboard() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        let writer = MockClipboardWriter()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), clipboard: writer)
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        viewModel.copyTranslation()
        XCTAssertEqual(writer.copied, ["Hallo Welt"], "The Copy button must put the translation on the clipboard")
        XCTAssertTrue(viewModel.copyConfirmation, "The button must confirm the copy")
    }

    @MainActor
    func testCopyTranslationWithEmptyResultWritesNothing() {
        let writer = MockClipboardWriter()
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: makeTestPreferences(), clipboard: writer)
        viewModel.copyTranslation()
        XCTAssertTrue(writer.copied.isEmpty, "Copying an empty result must not touch the clipboard")
    }

    // MARK: - M6: swap button

    @MainActor
    func testSwapExchangesLanguagesAndRetranslatesResult() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world" // auto-detect source
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "Hallo Welt")
        await viewModel.swapLanguages()
        XCTAssertEqual(viewModel.sourceLanguage, .german, "The old target becomes the source")
        XCTAssertEqual(viewModel.targetLanguage, .english, "The detected source becomes the new target")
        XCTAssertEqual(viewModel.sourceText, "Hallo Welt", "The result moves into the source box")
        XCTAssertEqual(mock.calls.count, 2, "The swapped text is translated immediately")
        XCTAssertEqual(mock.calls[1].source, .german)
        XCTAssertEqual(mock.calls[1].target, .english)
    }

    @MainActor
    func testSwapWithFixedSourceUsesItAsNewTarget() async {
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceLanguage = SupportedLanguage(code: "fr", name: "French")
        viewModel.targetLanguage = .german
        await viewModel.swapLanguages()
        XCTAssertEqual(viewModel.sourceLanguage, .german)
        XCTAssertEqual(viewModel.targetLanguage, SupportedLanguage(code: "fr", name: "French"))
        XCTAssertEqual(mock.calls.count, 0, "Without a result there is nothing to retranslate")
    }

    @MainActor
    func testSwapWithoutDetectedLanguageKeepsPreviousTargetAsNewTarget() async {
        let mock = MockTranslationService()
        mock.detected = nil // nothing detected yet
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german
        await viewModel.swapLanguages()
        XCTAssertEqual(viewModel.sourceLanguage, .german)
        // Issue #10: the same language on both sides is allowed now, so with
        // nothing detected the previous target simply becomes the new target.
        XCTAssertEqual(viewModel.targetLanguage, .german)
    }

    @MainActor
    func testSwapWithIdenticalLanguagesIsANoOp() async {
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceLanguage = .english
        viewModel.targetLanguage = .english // identical languages
        await viewModel.swapLanguages()
        XCTAssertEqual(viewModel.sourceLanguage, .english, "Swapping two identical languages must be a no-op")
        XCTAssertEqual(viewModel.targetLanguage, .english)
        XCTAssertEqual(mock.calls.count, 0, "Nothing to retranslate without a result")
    }

    // MARK: - M6: character count

    @MainActor
    func testCharacterCountFollowsSourceText() {
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: makeTestPreferences())
        XCTAssertEqual(viewModel.characterCount, 0)
        viewModel.sourceText = "Hello"
        XCTAssertEqual(viewModel.characterCount, 5)
        viewModel.sourceText = "Hallo Welt"
        XCTAssertEqual(viewModel.characterCount, 10)
    }

    // MARK: - M6: auto-select result after a shortcut-triggered translation

    @MainActor
    func testTriggeredTranslationRequestsResultSelection() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = .german // detected English != preferred target German
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        let before = viewModel.selectResultSignal
        await viewModel.applyTriggeredText("Hello world")
        XCTAssertEqual(viewModel.selectResultSignal, before + 1,
                       "A successful shortcut-triggered translation must preselect the result")
    }

    @MainActor
    func testFailedTriggeredTranslationDoesNotRequestSelection() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.translationFailed
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), debouncer: Debouncer(delay: 60))
        let before = viewModel.selectResultSignal
        await viewModel.applyTriggeredText("Hello world")
        XCTAssertEqual(viewModel.selectResultSignal, before,
                       "A failed translation must not trigger result selection")
        XCTAssertEqual(viewModel.errorState, .generic("Translation failed. Please try again."))
    }

    // MARK: - M6: window position memory

    func testWindowFrameStoreRoundTrip() {
        let store = WindowFrameStore(defaults: UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!)
        XCTAssertNil(store.load(), "Nothing saved yet -> nil")
        let frame = CGRect(x: 120.5, y: 80.25, width: 700, height: 360)
        store.save(frame)
        XCTAssertEqual(store.load(), frame)
    }

    func testWindowFrameStorePersistsAcrossInstances() {
        let suite = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        WindowFrameStore(defaults: suite).save(CGRect(x: 1, y: 2, width: 700, height: 360))
        let reloaded = WindowFrameStore(defaults: suite)
        XCTAssertEqual(reloaded.load(), CGRect(x: 1, y: 2, width: 700, height: 360),
                       "The saved frame must survive an app relaunch (fresh store over the same defaults)")
    }

    func testWindowFrameStoreRejectsInvalidFramesAndData() {
        let defaults = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        let store = WindowFrameStore(defaults: defaults)
        store.save(CGRect(x: 0, y: 0, width: 0, height: 360)) // zero width
        store.save(CGRect(x: Double.nan, y: 0, width: 700, height: 360)) // NaN origin
        XCTAssertNil(store.load(), "Invalid frames must not be stored")
        defaults.set(Data("not json".utf8), forKey: "translatorWindowFrame")
        XCTAssertNil(store.load(), "Corrupt stored data must load as nil, not crash")
        store.save(CGRect(x: 10, y: 20, width: 700, height: 360))
        store.clear()
        XCTAssertNil(store.load(), "clear() must forget the saved frame")
    }

    // MARK: - M6 acceptance: reset to defaults in Preferences

    @MainActor
    func testResetToDefaultsRestoresOwnerSpecifiedDefaults() {
        let prefs = makeTestPreferences()
        // Move everything away from the defaults first.
        prefs.preferredTargetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        prefs.sourceLanguageMode = .fixed
        prefs.fixedSourceLanguage = SupportedLanguage(code: "es", name: "Spanish")
        prefs.triggerChord = ShortcutChord(key: "S", modifiers: ModifierFlag.command.rawValue | ModifierFlag.shift.rawValue)
        prefs.resetToDefaults()
        XCTAssertEqual(prefs.preferredTargetLanguage, .english, "Reset must restore English as the preferred target")
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect, "Reset must restore auto-detect source mode")
        XCTAssertEqual(prefs.fixedSourceLanguage, .english, "Reset must restore the default fixed source (English)")
        XCTAssertEqual(prefs.triggerChord, .default, "Reset must restore double Cmd+C")
    }

    @MainActor
    func testResetToDefaultsPersistsAcrossReload() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.preferredTargetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        prefs.triggerChord = ShortcutChord(key: "X", modifiers: ModifierFlag.command.rawValue)
        prefs.resetToDefaults()
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.preferredTargetLanguage, .english)
        XCTAssertEqual(reloaded.sourceLanguageMode, .autoDetect)
        XCTAssertEqual(reloaded.triggerChord, .default)
    }

    @MainActor
    func testResetToDefaultsLeavesLaunchAtLoginUnchanged() {
        let prefs = makeTestPreferences()
        prefs.launchAtLogin = true
        prefs.preferredTargetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        prefs.resetToDefaults()
        XCTAssertTrue(prefs.launchAtLogin, "Reset to defaults must not touch the launch-at-login toggle")
    }

    // MARK: - M6 acceptance: auto-detect can be restored after a swap

    @MainActor
    func testEnableAutoDetectRestoresAutoDetectAfterSwap() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        await viewModel.swapLanguages()
        XCTAssertNotNil(viewModel.sourceLanguage, "After a swap the source is a fixed language")
        viewModel.enableAutoDetect()
        XCTAssertNil(viewModel.sourceLanguage, "The Auto control must switch the source back to auto-detect")
        viewModel.targetLanguage = .german // keep the languages different (issue #10 allows same, but this test checks auto-detect)
        viewModel.sourceText = "Bonjour"
        await viewModel.translateNow()
        XCTAssertNil(mock.calls.last?.source, "With auto-detect restored, the engine gets a nil source (auto-detect)")
    }

    @MainActor
    func testAutoDetectIsTheDefaultSourceMode() {
        let prefs = makeTestPreferences()
        XCTAssertEqual(prefs.sourceLanguageMode, .autoDetect)
        XCTAssertNil(prefs.effectiveSourceLanguage)
        let viewModel = TranslatorViewModel(service: MockTranslationService(), preferences: prefs)
        XCTAssertNil(viewModel.sourceLanguage, "The window must start in auto-detect mode")
    }

    // MARK: - M7: always-on-top preference

    @MainActor
    func testAlwaysOnTopDefaultsToOff() {
        let prefs = makeTestPreferences()
        XCTAssertFalse(prefs.alwaysOnTop, "Floating window must default to off")
    }

    @MainActor
    func testAlwaysOnTopPersistsAcrossReload() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.alwaysOnTop = true
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertTrue(reloaded.alwaysOnTop, "The always-on-top choice must survive an app relaunch")
        prefs.alwaysOnTop = false
        let reloadedOff = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertFalse(reloadedOff.alwaysOnTop)
    }

    @MainActor
    func testResetToDefaultsRestoresAlwaysOnTopOff() {
        let prefs = makeTestPreferences()
        prefs.alwaysOnTop = true
        prefs.resetToDefaults()
        XCTAssertFalse(prefs.alwaysOnTop, "Reset to defaults must restore floating window to off")
    }

    // MARK: - M7 owner acceptance: text box font size preference

    @MainActor
    func testPaneFontSizeDefaultsToMedium() {
        let prefs = makeTestPreferences()
        XCTAssertEqual(prefs.paneFontSize, .medium, "Font size must default to medium")
    }

    @MainActor
    func testPaneFontSizePointSizesAreOrderedAndReasonable() {
        XCTAssertLessThan(PaneFontSize.small.pointSize, PaneFontSize.medium.pointSize)
        XCTAssertLessThan(PaneFontSize.medium.pointSize, PaneFontSize.large.pointSize)
        XCTAssertTrue(PaneFontSize.allCases.allSatisfy { $0.pointSize >= 10 && $0.pointSize <= 20 },
                      "Sizes must stay reasonable for the compact ~700x360 window")
        XCTAssertEqual(PaneFontSize.medium.pointSize, 13, "Medium must match the previous system text size")
    }

    @MainActor
    func testPaneFontSizePersistsAcrossReload() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.paneFontSize = .large
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.paneFontSize, .large, "The font size choice must survive an app relaunch")
        prefs.paneFontSize = .small
        let reloadedSmall = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloadedSmall.paneFontSize, .small)
    }

    @MainActor
    func testPaneFontSizeIgnoresUnknownStoredValues() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set("huge", forKey: "paneFontSize")
        let prefs = Preferences(defaults: defaults)
        XCTAssertEqual(prefs.paneFontSize, .medium, "An unknown stored value must fall back to medium")
    }

    @MainActor
    func testResetToDefaultsRestoresMediumFontSize() {
        let prefs = makeTestPreferences()
        prefs.paneFontSize = .large
        prefs.resetToDefaults()
        XCTAssertEqual(prefs.paneFontSize, .medium, "Reset to defaults must restore medium font size")
    }

    // MARK: - M7: history store (real SwiftData, in-memory database)

    @MainActor
    func testHistoryStoreKeepsNewestFirst() throws {
        let store = try makeInMemoryHistoryStore()
        store.add(HistoryEntry(id: UUID(), sourceText: "one", translation: "eins",
                               sourceLanguageCode: "en", targetLanguageCode: "de",
                               timestamp: Date(timeIntervalSince1970: 1000)))
        store.add(HistoryEntry(id: UUID(), sourceText: "two", translation: "zwei",
                               sourceLanguageCode: "en", targetLanguageCode: "de",
                               timestamp: Date(timeIntervalSince1970: 2000)))
        let recent = store.recent(limit: 20)
        XCTAssertEqual(recent.map(\.sourceText), ["two", "one"], "Newest entry must come first")
    }

    @MainActor
    func testHistoryStoreIsCappedAtTwentyEntries() throws {
        let store = try makeInMemoryHistoryStore()
        for i in 0..<25 {
            store.add(HistoryEntry(id: UUID(), sourceText: "text \(i)", translation: "erg \(i)",
                                   sourceLanguageCode: "en", targetLanguageCode: "de",
                                   timestamp: Date(timeIntervalSince1970: TimeInterval(1000 + i))))
        }
        let all = store.recent(limit: 100)
        XCTAssertEqual(all.count, 20, "History must keep only the last 20 translations")
        XCTAssertEqual(all.first?.sourceText, "text 24", "The newest entry must be kept")
        XCTAssertEqual(all.last?.sourceText, "text 5", "The oldest entries must be dropped")
    }

    @MainActor
    func testHistoryStoreClear() throws {
        let store = try makeInMemoryHistoryStore()
        store.add(HistoryEntry(id: UUID(), sourceText: "one", translation: "eins",
                               sourceLanguageCode: nil, targetLanguageCode: "de"))
        XCTAssertEqual(store.recent(limit: 20).count, 1)
        store.clear()
        XCTAssertTrue(store.recent(limit: 20).isEmpty, "clear() must delete all entries")
    }

    // MARK: - M7: view model records and restores history

    @MainActor
    func testSuccessfulTranslationIsRecordedInHistory() async {
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german // German source with the default English target: no same-language switch
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), history: history)
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(history.entries.count, 1, "A successful translation must be recorded")
        let entry = history.entries[0]
        XCTAssertEqual(entry.sourceText, "Hallo Welt")
        XCTAssertEqual(entry.translation, "Hello world")
        XCTAssertEqual(entry.sourceLanguageCode, "de", "Auto-detected source language must be stored")
        XCTAssertEqual(entry.targetLanguageCode, "en")
        XCTAssertEqual(viewModel.historyEntries.count, 1, "The window must show the new entry")
    }

    @MainActor
    func testFailedTranslationIsNotRecordedInHistory() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.translationFailed
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), history: history)
        viewModel.sourceText = "Hello"
        await viewModel.translateNow()
        XCTAssertTrue(history.entries.isEmpty, "A failed translation must not enter the history")
        XCTAssertTrue(viewModel.historyEntries.isEmpty)
    }

    @MainActor
    func testTriggeredTranslationIsRecordedInHistory() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let prefs = makeTestPreferences()
        prefs.preferredTargetLanguage = .german // detected English != preferred target German
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, history: history)
        await viewModel.applyTriggeredText("Hello world")
        XCTAssertEqual(history.entries.count, 1, "A shortcut-triggered translation must be recorded too")
        XCTAssertEqual(history.entries[0].translation, "Hallo Welt")
    }

    @MainActor
    func testRestoreFromHistoryFillsTheWindowWithoutAddingAnEntry() async {
        let mock = MockTranslationService()
        mock.result = "Hello world"
        mock.detected = .german // German source with the default English target: no same-language switch
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), history: history)
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow()
        XCTAssertEqual(history.entries.count, 1)
        let entry = history.entries[0]
        XCTAssertEqual(entry.targetLanguageCode, "en")

        // Change the window, then restore the history entry. The target change
        // happens while the source is empty, so it must not re-translate (issue #11).
        viewModel.sourceText = ""
        viewModel.targetLanguage = .german
        viewModel.sourceText = "Something else"
        await viewModel.restoreFromHistory(entry)
        XCTAssertEqual(viewModel.sourceText, "Hallo Welt", "Restoring must put the entry's text into the source box")
        XCTAssertEqual(viewModel.targetLanguage, .english, "Restoring must restore the entry's target language")
        XCTAssertEqual(viewModel.translation, "Hello world")
        XCTAssertEqual(history.entries.count, 1, "Restoring a history entry must not record a duplicate")
    }

    @MainActor
    func testClearHistoryEmptiesTheList() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let history = MockHistoryStore()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(), history: history)
        viewModel.targetLanguage = .german // detected English != target German
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.historyEntries.count, 1)
        viewModel.clearHistory()
        XCTAssertTrue(viewModel.historyEntries.isEmpty)
        XCTAssertTrue(history.entries.isEmpty)
    }

    @MainActor
    func testHistoryIsLoadedFromTheStoreAtStartup() {
        let history = MockHistoryStore()
        history.add(HistoryEntry(id: UUID(), sourceText: "old one", translation: "alt eins",
                                 sourceLanguageCode: "en", targetLanguageCode: "de",
                                 timestamp: Date(timeIntervalSince1970: 1000)))
        history.add(HistoryEntry(id: UUID(), sourceText: "new two", translation: "neu zwei",
                                 sourceLanguageCode: "en", targetLanguageCode: "de",
                                 timestamp: Date(timeIntervalSince1970: 2000)))
        let viewModel = TranslatorViewModel(service: MockTranslationService(),
                                            preferences: makeTestPreferences(), history: history)
        XCTAssertEqual(viewModel.historyEntries.map(\.sourceText), ["new two", "old one"],
                       "The window must start with the stored history, newest first")
    }

    // MARK: - M7 owner request: Clear button

    @MainActor
    func testClearSourceEmptiesSourceTranslationAndError() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german // detected English != target German
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertFalse(viewModel.translation.isEmpty)
        let callsBefore = mock.calls.count

        viewModel.clearSource()
        XCTAssertEqual(viewModel.sourceText, "", "Clear must empty the source box")
        XCTAssertEqual(viewModel.translation, "", "Clear must clear the translation too")
        XCTAssertNil(viewModel.detectedLanguage)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.errorState)
        XCTAssertEqual(mock.calls.count, callsBefore, "Clearing must not call the translation service")
    }

    @MainActor
    func testClearSourceClearsAnErrorState() async {
        let mock = MockTranslationService()
        mock.error = TranslationError.translationFailed
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.sourceText = "Hello"
        await viewModel.translateNow()
        XCTAssertNotNil(viewModel.errorMessage)
        viewModel.clearSource()
        XCTAssertNil(viewModel.errorMessage, "Clear must also dismiss a shown error")
        XCTAssertNil(viewModel.errorState)
    }

    @MainActor
    func testClearSourceOnEmptySourceIsSafeAndDoesNotTranslate() async {
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.clearSource()
        XCTAssertEqual(viewModel.sourceText, "")
        XCTAssertEqual(viewModel.translation, "")
        XCTAssertEqual(mock.calls.count, 0, "Clearing an already-empty source must not translate")
    }

    @MainActor
    func testClearSourceCancelsAPendingAutoTranslate() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        // Long debounce: the auto-translate is still pending when Clear is pressed.
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(),
                                            debouncer: Debouncer(delay: 0.3))
        viewModel.sourceText = "Hello world" // schedules a debounced translation
        viewModel.clearSource()
        try? await Task.sleep(nanoseconds: 500_000_000) // longer than the debounce
        XCTAssertEqual(mock.calls.count, 0, "A pending auto-translate must be cancelled by Clear")
    }

    // MARK: - Issue #1: emptying the source clears the destination

    @MainActor
    func testEmptyingTheSourceClearsTheTranslationImmediately() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german // detected English != target German
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "Hallo Welt")

        viewModel.sourceText = "" // select all + delete
        XCTAssertEqual(viewModel.translation, "",
                       "An empty source must clear the destination immediately (issue #1)")
        XCTAssertNil(viewModel.detectedLanguage)
        XCTAssertNil(viewModel.errorMessage)
        XCTAssertNil(viewModel.errorState)
    }

    @MainActor
    func testTypingNewTextAfterEmptyingTheSourceStillTranslates() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        mock.detected = .english
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences())
        viewModel.targetLanguage = .german // detected English != target German
        viewModel.sourceText = "Hello world"
        await viewModel.translateNow()
        viewModel.sourceText = ""
        XCTAssertEqual(viewModel.translation, "")

        mock.result = "Bonjour le monde"
        viewModel.sourceText = "Hello again"
        await viewModel.translateNow()
        XCTAssertEqual(viewModel.translation, "Bonjour le monde",
                       "Typing new source text after clearing must translate normally (issue #1)")
    }

    @MainActor
    func testEmptyingTheSourceCancelsAPendingAutoTranslate() async {
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        // Long debounce: the auto-translate is still pending when the text is deleted.
        let viewModel = TranslatorViewModel(service: mock, preferences: makeTestPreferences(),
                                            debouncer: Debouncer(delay: 0.3))
        viewModel.sourceText = "Hello world" // schedules a debounced translation
        viewModel.sourceText = ""             // deleted before the debounce fires
        XCTAssertEqual(viewModel.translation, "")
        try? await Task.sleep(nanoseconds: 500_000_000) // longer than the debounce
        XCTAssertEqual(mock.calls.count, 0,
                       "A pending auto-translate must be cancelled when the source is emptied (issue #1)")
    }

    // MARK: - Issue #2: spell checking in the source box

    func testSpellCheckLanguageFollowsTheSelectedSourceLanguage() {
        XCTAssertEqual(SpellCheckLanguage.forSource(.german), "de")
        XCTAssertEqual(SpellCheckLanguage.forSource(.english), "en")
        XCTAssertEqual(SpellCheckLanguage.forSource(SupportedLanguage(code: "fr", name: "French")), "fr")
        XCTAssertEqual(SpellCheckLanguage.forSource(SupportedLanguage(code: "zh-Hans", name: "Chinese (Simplified)")), "zh-Hans")
        XCTAssertEqual(SpellCheckLanguage.forSource(SupportedLanguage(code: "ja", name: "Japanese")), "ja")
        XCTAssertEqual(SpellCheckLanguage.forSource(SupportedLanguage(code: "uk", name: "Ukrainian")), "uk")
    }

    func testSpellCheckLanguageIsAutomaticWhenNoSourceLanguageIsSet() {
        XCTAssertNil(SpellCheckLanguage.forSource(nil),
                     "With \"Detect language\" (nil source) the system must detect the spell-check language automatically")
    }

    func testSpellCheckLanguageCoversEverySupportedLanguage() {
        for language in SupportedLanguage.all {
            XCTAssertNotNil(SpellCheckLanguage.forSource(language),
                            "Every offered source language (\(language.code)) must map to a spell-check language")
        }
    }

    func testSpellCheckLanguageFallsBackToAutomaticForUnknownCodes() {
        XCTAssertNil(SpellCheckLanguage.forCode("xx"), "A language the Mac's spell checker does not know falls back to automatic")
        XCTAssertNil(SpellCheckLanguage.forCode(""), "An empty code falls back to automatic")
    }

    @MainActor
    func testSpellCheckingDefaultsToOnAndAutocorrectionToOff() {
        let prefs = makeTestPreferences()
        XCTAssertTrue(prefs.spellCheckingEnabled, "Spell checking must default to on (issue #2)")
        XCTAssertFalse(prefs.autocorrectionEnabled, "Autocorrection must default to off — nothing is replaced automatically (issue #2)")
    }

    @MainActor
    func testSpellCheckPreferencesPersistAcrossReload() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.spellCheckingEnabled = false
        prefs.autocorrectionEnabled = true
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertFalse(reloaded.spellCheckingEnabled, "The spell-checking choice must survive an app relaunch")
        XCTAssertTrue(reloaded.autocorrectionEnabled, "The autocorrection choice must survive an app relaunch")
    }

    @MainActor
    func testResetToDefaultsRestoresSpellCheckingOnAndAutocorrectionOff() {
        let prefs = makeTestPreferences()
        prefs.spellCheckingEnabled = false
        prefs.autocorrectionEnabled = true
        prefs.resetToDefaults()
        XCTAssertTrue(prefs.spellCheckingEnabled, "Reset to defaults must restore spell checking to on")
        XCTAssertFalse(prefs.autocorrectionEnabled, "Reset to defaults must restore autocorrection to off")
    }

    /// Source-level guard: the source pane really gets the spell-check settings
    /// (live from the preferences + the selected source language) while the
    /// translation pane stays without spell checking, and Preferences offers
    /// both toggles (issue #2).
    func testSourcePaneGetsSpellCheckingAndOutputPaneDoesNot() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("isSpellCheckingEnabled: preferences.spellCheckingEnabled"),
                      "The source pane must bind continuous spell checking to the preference (live)")
        XCTAssertTrue(view.contains("isAutocorrectionEnabled: preferences.autocorrectionEnabled"),
                      "The source pane must bind autocorrection to the preference (live)")
        XCTAssertTrue(view.contains("spellCheckLanguage: SpellCheckLanguage.forSource(viewModel.sourceLanguage)"),
                      "The spell-check language must follow the selected source language")
        // The output (translation) pane must explicitly stay without spell checking.
        let outputPane = view.contains("isSpellCheckingEnabled: false")
        XCTAssertTrue(outputPane, "The translation box must stay without spell checking (issue #2)")
        XCTAssertTrue(view.contains("textView.isContinuousSpellCheckingEnabled = isSpellCheckingEnabled"),
                      "The text view must enable the system's continuous spell checking")
        XCTAssertTrue(view.contains("textView.isAutomaticSpellingCorrectionEnabled = isAutocorrectionEnabled"),
                      "The text view must wire the autocorrection toggle")
        XCTAssertTrue(view.contains("textView.typingAttributes[Self.languageAttribute] = language"),
                      "The spell-check language must be applied via the text's language attribute")
        XCTAssertTrue(view.contains("textView.typingAttributes.removeValue(forKey: Self.languageAttribute)"),
                      "A nil spell-check language must leave the system in \"Automatic by Language\" mode")
        let prefsView = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(prefsView.contains("Toggle(\"Spell checking\", isOn: $preferences.spellCheckingEnabled)"),
                      "Preferences must offer the \"Spell checking\" toggle")
        XCTAssertTrue(prefsView.contains("Toggle(\"Autocorrection\", isOn: $preferences.autocorrectionEnabled)"),
                      "Preferences must offer the \"Autocorrection\" toggle")
    }

    // MARK: - M8/M10: release versioning (menu bar version line)

    func testAppVersionMenuTitleFormatsTheVersion() {
        XCTAssertEqual(AppVersion.menuTitle(for: "1.0.0", build: "1"), "MacOSTranslator 1.0.0 (build 1)")
        XCTAssertEqual(AppVersion.menuTitle(for: "1.2.3", build: "10"), "MacOSTranslator 1.2.3 (build 10)")
    }

    func testAppVersionComesFromTheBundleInfoDictionary() {
        // The test target is built with the same MARKETING_VERSION (1.7.0) and
        // CURRENT_PROJECT_VERSION (23) as the app, so its generated Info.plist
        // carries CFBundleShortVersionString = 1.7.0 and CFBundleVersion = 23.
        let bundle = Bundle(for: MacOSTranslatorTests.self)
        XCTAssertEqual(AppVersion.versionString(in: bundle), "1.7.0")
        XCTAssertEqual(AppVersion.buildString(in: bundle), "23")
        XCTAssertEqual(AppVersion.versionWithBuild(in: bundle), "1.7.0 (build 23)")
        XCTAssertEqual(AppVersion.menuTitle(in: bundle), "MacOSTranslator 1.7.0 (build 23)")
    }

    // MARK: - M10: version display everywhere (incl. build number)

    func testAppVersionDisplayStringFormatsVersionAndBuild() {
        XCTAssertEqual(AppVersion.displayString(version: "1.1.0", build: "3"), "1.1.0 (build 3)")
        XCTAssertEqual(AppVersion.displayString(version: "2.0.0", build: "12"), "2.0.0 (build 12)")
    }

    func testAppVersionFallsBackWhenTheBundleCarriesNoVersionOrBuild() throws {
        // A bundle whose Info.plist has neither key must fall back to 0.0.0 / 0.
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AppVersionFallback-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict></dict></plist>"
            .write(to: dir.appendingPathComponent("Info.plist"), atomically: true, encoding: .utf8)
        let bundle = Bundle(path: dir.path)
        XCTAssertNotNil(bundle)
        XCTAssertEqual(AppVersion.versionString(in: bundle!), "0.0.0")
        XCTAssertEqual(AppVersion.buildString(in: bundle!), "0")
        XCTAssertEqual(AppVersion.versionWithBuild(in: bundle!), "0.0.0 (build 0)")
        XCTAssertEqual(AppVersion.menuTitle(in: bundle!), "MacOSTranslator 0.0.0 (build 0)")
    }

    func testAvailableUpdateComparesVersionNumericallyThenBuild() {
        let v190b5 = AvailableUpdate(version: "1.9.0", build: "5")
        let v1100b1 = AvailableUpdate(version: "1.10.0", build: "1")
        let v1100b2 = AvailableUpdate(version: "1.10.0", build: "2")
        let v200b1 = AvailableUpdate(version: "2.0.0", build: "1")
        XCTAssertTrue(v1100b1.isNewer(than: v190b5), "1.10.0 must beat 1.9.0 (numeric, not alphabetical)")
        XCTAssertFalse(v190b5.isNewer(than: v1100b1))
        XCTAssertTrue(v1100b2.isNewer(than: v1100b1), "Same version: the higher build number wins")
        XCTAssertFalse(v1100b1.isNewer(than: v1100b2))
        XCTAssertTrue(v200b1.isNewer(than: v1100b2))
        XCTAssertFalse(v1100b2.isNewer(than: v1100b2), "An update is not newer than itself")
        XCTAssertEqual(v1100b2.displayString, "1.10.0 (build 2)")
    }

    /// Stand-in for the update feed (M10): returns a canned newest update, so
    /// no network runs inside the tests.
    final class MockFeedInfo: UpdateFeedInfoProviding {
        var update: AvailableUpdate?
        private(set) var calls = 0
        func newestAvailableUpdate(completion: @escaping (AvailableUpdate?) -> Void) {
            calls += 1
            completion(update)
        }
    }

    private func appcastXML(_ items: String) -> String {
        """
        <?xml version="1.0" standalone="yes"?>
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
            <channel>
                <title>MacOSTranslator</title>
        \(items)
            </channel>
        </rss>
        """
    }

    private func appcastItem(version: String, build: String) -> String {
        """
                <item>
                    <title>\(version)</title>
                    <sparkle:version>\(build)</sparkle:version>
                    <sparkle:shortVersionString>\(version)</sparkle:shortVersionString>
                </item>
        """
    }

    func testAppcastParserPicksTheNewestItem() {
        let xml = appcastXML(
            appcastItem(version: "1.9.0", build: "5") +
            appcastItem(version: "1.10.0", build: "1") +
            appcastItem(version: "1.10.0", build: "2")
        )
        let newest = AppcastParser.newestUpdate(from: Data(xml.utf8))
        XCTAssertEqual(newest, AvailableUpdate(version: "1.10.0", build: "2"))
    }

    func testAppcastParserReadsASingleItem() {
        let xml = appcastXML(appcastItem(version: "1.1.0", build: "3"))
        XCTAssertEqual(AppcastParser.newestUpdate(from: Data(xml.utf8)),
                       AvailableUpdate(version: "1.1.0", build: "3"))
    }

    func testAppcastParserReturnsNilForMalformedOrEmptyFeeds() {
        XCTAssertNil(AppcastParser.newestUpdate(from: Data("not xml at all".utf8)))
        XCTAssertNil(AppcastParser.newestUpdate(from: Data(appcastXML("").utf8)),
                     "A feed without items must yield nil")
        // An item missing the sparkle attributes must be skipped.
        let xml = appcastXML("<item><title>broken</title></item>")
        XCTAssertNil(AppcastParser.newestUpdate(from: Data(xml.utf8)))
    }

    /// The committed repo appcast must announce the same version AND build
    /// number as the app bundle — that is what the Preferences "Updates"
    /// section shows as "newest available version".
    func testRepoAppcastAnnouncesTheCurrentVersionAndBuild() throws {
        let appcast = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("appcast.xml")
        let data = try Data(contentsOf: appcast)
        let bundle = Bundle(for: MacOSTranslatorTests.self)
        XCTAssertEqual(AppcastParser.newestUpdate(from: data),
                       AvailableUpdate(version: AppVersion.versionString(in: bundle),
                                       build: AppVersion.buildString(in: bundle)),
                       "appcast.xml must announce the current version and build number")
    }

    @MainActor
    func testUpdateFeedInfoModelShowsTheNewestAvailableVersion() async throws {
        let feed = MockFeedInfo()
        feed.update = AvailableUpdate(version: "1.2.0", build: "4")
        let model = UpdateFeedInfoModel(feed: feed)
        XCTAssertNil(model.newestAvailable)
        model.refresh()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(feed.calls, 1)
        XCTAssertEqual(model.newestAvailable, AvailableUpdate(version: "1.2.0", build: "4"))
    }

    @MainActor
    func testUpdateFeedInfoModelHandlesAnUnavailableFeed() async throws {
        let feed = MockFeedInfo() // update = nil, like a failed download
        let model = UpdateFeedInfoModel(feed: feed)
        model.refresh()
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(feed.calls, 1)
        XCTAssertNil(model.newestAvailable, "No line is shown when the feed is unavailable")
    }

    /// Source-level guard: the version (with build number) must really be shown
    /// in all three places — menu bar menu bottom line, translator window
    /// title bar, and Preferences → Updates.
    func testVersionWithBuildIsShownInMenuWindowTitleAndPreferences() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let appFile = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/MacOSTranslatorApp.swift"), encoding: .utf8)
        XCTAssertTrue(appFile.contains("menuItem(AppVersion.menuTitle(), action: nil)"),
                      "The menu bar menu's bottom line must use AppVersion.menuTitle() (version + build)")
        XCTAssertTrue(appFile.contains("Window(AppVersion.menuTitle(), id: \"translator\")"),
                      "The translator window's title bar must use AppVersion.menuTitle() (version + build)")
        let prefsFile = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(prefsFile.contains("Current version: \\(AppVersion.versionWithBuild())"),
                      "Preferences → Updates must show the current version + build from the app bundle")
        XCTAssertTrue(prefsFile.contains("Newest available version: \\(newest.displayString)"),
                      "Preferences → Updates must show the newest available version from the feed")
    }

    // MARK: - M8: Install-Update.command script

    /// <repo>/Install-Update.command, located relative to this source file.
    private func installUpdateScriptURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MacOSTranslatorTests/
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("Install-Update.command")
    }

    private func runProcess(_ launchPath: String, _ args: [String]) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(data: data, encoding: .utf8) ?? "")
    }

    func testInstallUpdateScriptExistsInTheRepoRoot() {
        XCTAssertTrue(FileManager.default.fileExists(atPath: installUpdateScriptURL().path),
                      "Install-Update.command must exist at the repo root")
    }

    func testInstallUpdateScriptHelpArgument() throws {
        let result = try runProcess("/bin/bash", [installUpdateScriptURL().path, "--help"])
        XCTAssertEqual(result.status, 0, "--help must exit 0: \(result.output)")
        XCTAssertTrue(result.output.contains("Usage"), "expected usage text, got: \(result.output)")
    }

    func testInstallUpdateScriptRejectsUnknownOption() throws {
        let result = try runProcess("/bin/bash", [installUpdateScriptURL().path, "--bogus"])
        XCTAssertEqual(result.status, 1, "an unknown option must exit 1")
        XCTAssertTrue(result.output.contains("Unknown option"), "expected an error message, got: \(result.output)")
    }

    func testInstallUpdateScriptInstallsDummyAppAndRemovesQuarantine() throws {
        let fileManager = FileManager.default
        let tmp = fileManager.temporaryDirectory
            .appendingPathComponent("InstallUpdateTest-\(UUID().uuidString)", isDirectory: true)
        let dest = tmp.appendingPathComponent("dest", isDirectory: true)
        try fileManager.createDirectory(at: tmp, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: dest, withIntermediateDirectories: true)
        // Stage a fake release folder: the script plus a dummy app bundle.
        try fileManager.copyItem(at: installUpdateScriptURL(),
                                 to: tmp.appendingPathComponent("Install-Update.command"))
        let dummyApp = tmp.appendingPathComponent("MacOSTranslator.app", isDirectory: true)
        try fileManager.createDirectory(at: dummyApp, withIntermediateDirectories: true)
        try "dummy".write(to: dummyApp.appendingPathComponent("Contents.txt"), atomically: true, encoding: .utf8)
        // Give the dummy app the quarantine attribute, like a freshly downloaded zip has.
        let setQuarantine = try runProcess("/usr/bin/xattr",
                                           ["-w", "com.apple.quarantine", "test-quarantine", dummyApp.path])
        XCTAssertEqual(setQuarantine.status, 0, "could not set the quarantine attribute on the dummy app")
        let before = try runProcess("/usr/bin/xattr", ["-l", dummyApp.path])
        XCTAssertTrue(before.output.contains("com.apple.quarantine"),
                      "dummy app should carry the quarantine attribute before the run")

        // Run the script against the temp destination, without launching the app.
        let scriptCopy = tmp.appendingPathComponent("Install-Update.command").path
        let result = try runProcess("/bin/bash", [scriptCopy, "--no-launch", dest.path])
        XCTAssertEqual(result.status, 0, "script failed: \(result.output)")

        // The app was installed into the destination folder…
        let installedApp = dest.appendingPathComponent("MacOSTranslator.app", isDirectory: true)
        XCTAssertTrue(fileManager.fileExists(atPath: installedApp.appendingPathComponent("Contents.txt").path),
                      "the dummy app must be copied to the destination folder")
        // …and the quarantine attribute is gone from both the unpacked app and the installed copy.
        let after = try runProcess("/usr/bin/xattr", ["-l", dummyApp.path])
        XCTAssertFalse(after.output.contains("com.apple.quarantine"),
                       "the script must remove the quarantine attribute from the app")
        let installedAttrs = try runProcess("/usr/bin/xattr", ["-l", installedApp.path])
        XCTAssertFalse(installedAttrs.output.contains("com.apple.quarantine"))
        // The script reports its steps, including the Accessibility permission check.
        XCTAssertTrue(result.output.contains("Quarantine attribute removed"))
        XCTAssertTrue(result.output.contains("Accessibility permission"))
    }

    // MARK: - M9: automatic updates (Sparkle)

    /// Stand-in for the shared Sparkle updater: models the real SPUUpdater's
    /// behavior — stored, persisted settings that are always read live (never
    /// cached), plus a "check now" call counter. Records what the Preferences
    /// "Updates" section does, without touching Sparkle. Issue #4: there is no
    /// auto-install setting anymore — auto-download is permanently off.
    @MainActor
    final class MockUpdateSettings: UpdateSettingsControlling {
        // Persisted "default", like Sparkle's SUEnableAutomaticChecks key.
        // Written externally (e.g. by Sparkle's first-run popup) as well as
        // through the settings.
        let store: UserDefaults
        private(set) var checkNowCalls = 0

        init(store: UserDefaults = UserDefaults(suiteName: "MockUpdater-\(UUID().uuidString)")!) {
            self.store = store
            if store.object(forKey: "automaticallyChecksForUpdates") == nil {
                store.set(UpdateSettingsDefaults.automaticallyChecksForUpdates, forKey: "automaticallyChecksForUpdates")
            }
        }

        var automaticallyChecksForUpdates: Bool {
            get { store.bool(forKey: "automaticallyChecksForUpdates") }
            set { store.set(newValue, forKey: "automaticallyChecksForUpdates") }
        }

        func checkForUpdatesNow() { checkNowCalls += 1 }

        /// Simulates an external write, like Sparkle's first-run popup choosing
        /// an update option behind the app's back.
        func simulateExternalChoice(checks: Bool) {
            store.set(checks, forKey: "automaticallyChecksForUpdates")
        }
    }

    func testUpdateFeedURLIsAStableRepoHostedAppcast() {
        XCTAssertTrue(UpdateFeed.urlString.hasPrefix("https://raw.githubusercontent.com/reneschiller/MacOStranslator/main/"),
                      "The feed must be a repo-hosted file on the default branch so the URL is stable")
        XCTAssertTrue(UpdateFeed.urlString.hasSuffix("/appcast.xml"), "The feed file must be appcast.xml")
        XCTAssertEqual(UpdateFeed.url, URL(string: UpdateFeed.urlString))
    }

    func testEmbeddedPublicKeyIsAValidEdDSAPublicKey() {
        XCTAssertTrue(UpdateSigning.isValidPublicKey(UpdateSigning.publicEDKey),
                      "SUPublicEDKey must be the base64 of a 32-byte Ed25519 public key")
        XCTAssertFalse(UpdateSigning.isValidPublicKey("not-base64!!"))
        XCTAssertFalse(UpdateSigning.isValidPublicKey(Data(repeating: 0, count: 31).base64EncodedString()),
                       "A 31-byte key is not a valid Ed25519 public key")
        // A Sparkle EdDSA signature is 64 bytes.
        XCTAssertTrue(UpdateSigning.isValidSignature(Data(repeating: 1, count: 64).base64EncodedString()))
        XCTAssertFalse(UpdateSigning.isValidSignature(Data(repeating: 1, count: 32).base64EncodedString()))
    }

    /// The app's Info.plist must carry the Sparkle settings (SUFeedURL,
    /// SUPublicEDKey); verify the checked-in Info.plist against the code
    /// constants, and that the Xcode project actually uses that file.
    func testProjectEmbedsSparkleFeedURLAndPublicKey() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // MacOSTranslatorTests/
            .deletingLastPathComponent() // repo root
        let pbxproj = repoRoot.appendingPathComponent("MacOSTranslator.xcodeproj/project.pbxproj")
        let projectText = try String(contentsOf: pbxproj, encoding: .utf8)
        XCTAssertTrue(projectText.contains("INFOPLIST_FILE = MacOSTranslator/Info.plist"),
                      "The app target must use the checked-in MacOSTranslator/Info.plist")
        XCTAssertTrue(projectText.contains("XCRemoteSwiftPackageReference"),
                      "Sparkle must be integrated via Swift Package Manager")
        XCTAssertTrue(projectText.contains("https://github.com/sparkle-project/Sparkle"),
                      "The Sparkle package must come from the official sparkle-project repository")

        let infoPlist = repoRoot.appendingPathComponent("MacOSTranslator/Info.plist")
        let plistText = try String(contentsOf: infoPlist, encoding: .utf8)
        XCTAssertTrue(plistText.contains("<key>SUFeedURL</key>\n\t<string>\(UpdateFeed.urlString)</string>"),
                      "Info.plist must set SUFeedURL to the feed URL")
        XCTAssertTrue(plistText.contains("<key>SUPublicEDKey</key>\n\t<string>\(UpdateSigning.publicEDKey)</string>"),
                      "Info.plist must set SUPublicEDKey to the EdDSA public key")
    }

    /// The repo-hosted appcast (the URL in SUFeedURL) must exist, describe the
    /// current version, and carry a valid EdDSA signature.
    func testAppcastDescribesTheCurrentVersionWithAValidSignature() throws {
        let appcast = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("appcast.xml")
        let text = try String(contentsOf: appcast, encoding: .utf8)
        let version = AppVersion.versionString(in: Bundle(for: MacOSTranslatorTests.self))
        XCTAssertTrue(text.contains("<sparkle:shortVersionString>\(version)</sparkle:shortVersionString>"),
                      "appcast.xml must announce the current app version (\(version))")
        XCTAssertTrue(text.contains("/releases/download/v\(version)/"),
                      "The enclosure must point at the GitHub Release asset of tag v\(version)")
        guard let sig = text.range(of: "sparkle:edSignature=\"").flatMap({ start -> String? in
            let rest = text.suffix(from: text.index(start.lowerBound, offsetBy: "sparkle:edSignature=\"".count))
            return rest.prefix(while: { $0 != "\"" }).description
        }) else {
            return XCTFail("appcast.xml must carry a sparkle:edSignature attribute")
        }
        XCTAssertTrue(UpdateSigning.isValidSignature(sig),
                      "The edSignature must be a base64-encoded 64-byte EdDSA signature")
    }

    @MainActor
    func testUpdateSettingsDefaults() {
        XCTAssertTrue(UpdateSettingsDefaults.automaticallyChecksForUpdates,
                      "\"Check for updates automatically\" must default to on")
        XCTAssertFalse(UpdateSettingsDefaults.automaticallyDownloadsUpdates,
                       "Auto-install must be permanently off (issue #4): updates install only via the user's click in Sparkle's dialog")
    }

    @MainActor
    func testUpdateSettingsWiringRoundTripsThroughTheProtocol() {
        // The same contract the Preferences "Updates" section binds to.
        let settings = MockUpdateSettings()
        XCTAssertTrue(settings.automaticallyChecksForUpdates, "Mock starts at the spec default (on)")
        settings.automaticallyChecksForUpdates = false
        XCTAssertFalse(settings.automaticallyChecksForUpdates, "The toggle must write through to the updater's setting")
        // ...and the write must persist, like Sparkle's standard defaults.
        let reloaded = MockUpdateSettings(store: settings.store)
        XCTAssertFalse(reloaded.automaticallyChecksForUpdates, "The toggled-off value must persist")
        settings.checkForUpdatesNow()
        settings.checkForUpdatesNow()
        XCTAssertEqual(settings.checkNowCalls, 2, "\"Check for updates now\" must reach the updater each time")
    }

    @MainActor
    func testUpdateSettingsReflectAnExternalChoiceImmediately() {
        // Regression test for the M9 owner-reported bug: Sparkle's first-run
        // popup writes the settings directly; the Preferences toggle must show
        // the new value, not a stale copy taken at launch.
        let settings = MockUpdateSettings()
        XCTAssertTrue(settings.automaticallyChecksForUpdates)
        settings.simulateExternalChoice(checks: true)
        XCTAssertTrue(settings.automaticallyChecksForUpdates,
                      "An external change must be visible through the settings immediately")
        settings.simulateExternalChoice(checks: false)
        XCTAssertFalse(settings.automaticallyChecksForUpdates,
                       "An external change to OFF must also be visible immediately (no caching)")
    }

    /// Regression guard for the M9 owner-reported bug: the Preferences
    /// "Check for updates automatically" toggle must bind DIRECTLY to the
    /// shared SPUUpdater's real property (live read, write-through — no cached
    /// snapshot), and "Check for updates now" must call the shared updater.
    func testPreferencesBindsCheckToggleDirectlyToTheSharedUpdater() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("get: { updater.automaticallyChecksForUpdates }"),
                      "The 'Check for updates automatically' toggle must read the updater's real property live")
        XCTAssertTrue(view.contains("set: { updater.automaticallyChecksForUpdates = $0 }"),
                      "The toggle must write straight through to the updater's real property")
        XCTAssertTrue(view.contains("updater.checkForUpdates()"),
                      "'Check for updates now' must call the shared updater")
        XCTAssertTrue(view.contains("SparkleUpdateController.shared") && view.contains("controller.updater"),
                      "The section must use the shared updater instance")
    }

    /// Issue #4: there must be no auto-install anywhere — the Preferences
    /// "Updates" section must not offer an "Install updates automatically"
    /// toggle, and the Sparkle-backed controller must force
    /// `automaticallyDownloadsUpdates` off at launch so Sparkle never
    /// downloads/installs silently (not even after the first-run popup's
    /// "automatically update and install" choice).
    func testAutoInstallIsRemovedAndPermanentlyOff() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertFalse(view.contains("Install updates automatically"),
                       "Preferences must no longer offer an auto-install toggle")
        XCTAssertFalse(view.contains("automaticallyDownloadsUpdates"),
                       "Preferences must no longer bind the auto-download property")
        let updater = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/SparkleUpdater.swift"), encoding: .utf8)
        XCTAssertTrue(updater.contains("automaticallyDownloadsUpdates = false"),
                      "The updater must force auto-download off at launch (issue #4)")
        // The testable contract mirrors the UI: no auto-install property.
        let settings = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/UpdateSettings.swift"), encoding: .utf8)
        XCTAssertFalse(settings.contains("var automaticallyDownloadsUpdates: Bool { get set }"),
                       "The UpdateSettingsControlling protocol must not expose an auto-install property")
    }

    // MARK: - Issue #5: popup on detected update + install button

    /// Issue #5: when a check finds an update, it becomes pending and the
    /// install action runs exactly once when triggered (popup "Install" or the
    /// Preferences "Install update" button).
    @MainActor
    func testPendingUpdateInstallRunsTheInstallActionExactlyOnce() {
        let store = PendingUpdateStore()
        XCTAssertNil(store.pendingUpdate)
        XCTAssertFalse(store.hasPendingUpdate)

        var installCalls = 0
        var skipCalls = 0
        let update = AvailableUpdate(version: "1.3.0", build: "7")
        store.updateFound(update, install: { installCalls += 1 }, skip: { skipCalls += 1 })

        XCTAssertEqual(store.pendingUpdate, update)
        XCTAssertTrue(store.hasPendingUpdate)

        store.installPendingUpdate()
        XCTAssertEqual(installCalls, 1, "The install action must run when the user chooses install")
        XCTAssertEqual(skipCalls, 0, "Installing must not run the skip action")
        XCTAssertNil(store.pendingUpdate, "After installing, no update is pending anymore")

        store.installPendingUpdate()
        XCTAssertEqual(installCalls, 1, "The install action must run at most once")
    }

    /// Issue #5: the popup's "Skip" runs the skip action exactly once and
    /// clears the pending update.
    @MainActor
    func testPendingUpdateSkipRunsTheSkipActionExactlyOnce() {
        let store = PendingUpdateStore()
        var installCalls = 0
        var skipCalls = 0
        store.updateFound(AvailableUpdate(version: "1.3.0", build: "7"),
                          install: { installCalls += 1 }, skip: { skipCalls += 1 })
        store.skipPendingUpdate()
        XCTAssertEqual(skipCalls, 1)
        XCTAssertEqual(installCalls, 0)
        XCTAssertNil(store.pendingUpdate)
        store.skipPendingUpdate()
        XCTAssertEqual(skipCalls, 1, "The skip action must run at most once")
    }

    /// Issue #5: a newly found update replaces an older pending one.
    @MainActor
    func testPendingUpdateIsReplacedByANewerFoundUpdate() {
        let store = PendingUpdateStore()
        var firstInstall = 0
        var secondInstall = 0
        store.updateFound(AvailableUpdate(version: "1.3.0", build: "7"), install: { firstInstall += 1 }, skip: {})
        store.updateFound(AvailableUpdate(version: "1.4.0", build: "8"), install: { secondInstall += 1 }, skip: {})
        XCTAssertEqual(store.pendingUpdate, AvailableUpdate(version: "1.4.0", build: "8"))
        store.installPendingUpdate()
        XCTAssertEqual(firstInstall, 0, "The replaced update's action must not run")
        XCTAssertEqual(secondInstall, 1)
    }

    /// Issue #5 source guard: the update driver must present a popup whenever a
    /// check finds an update (install/skip), and the Preferences Updates
    /// section must offer an install button for the pending update.
    func testUpdatePopupAndInstallButtonAreWired() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let updater = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/SparkleUpdater.swift"), encoding: .utf8)
        XCTAssertTrue(updater.contains("func showUpdateFound(with appcastItem: SUAppcastItem"),
                      "The user driver must override the 'update found' callback to show the popup")
        XCTAssertTrue(updater.contains("NSAlert()"), "The popup must be a real alert window")
        XCTAssertTrue(updater.contains("Install Update") && updater.contains("Skip This Version"),
                      "The popup must ask instantly for installation or skip")
        XCTAssertTrue(updater.contains("NSApp.activate(ignoringOtherApps: true)"),
                      "The popup must bring the menu bar app to the front so it is seen")
        XCTAssertTrue(updater.contains("store.updateFound("),
                      "A found update must be recorded so Preferences can offer install")
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("promptStore.pendingUpdate"),
                      "Preferences must show the install button when an update is pending")
        XCTAssertTrue(view.contains("promptStore.installPendingUpdate()"),
                      "The install button must trigger the update")
    }

    /// Owner-reported: an automatic update check must also run shortly after
    /// every app launch (Sparkle's own schedule alone checks only once a day),
    /// so a newly published version triggers the popup right after opening the
    /// app. Guard that the launch check is scheduled and respects the
    /// "check automatically" toggle.
    func testLaunchUpdateCheckIsScheduled() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let updater = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/SparkleUpdater.swift"), encoding: .utf8)
        XCTAssertTrue(updater.contains("scheduleLaunchUpdateCheck()"),
                      "The controller must schedule an update check at launch")
        XCTAssertTrue(updater.contains("updater.checkForUpdatesInBackground()"),
                      "The launch check must run as a background update check")
        XCTAssertTrue(updater.contains("updater.automaticallyChecksForUpdates"),
                      "The launch check must respect the 'Check for updates automatically' toggle")
        XCTAssertTrue(updater.contains("asyncAfter"),
                      "The launch check must be delayed until the app has finished launching")
    }

    // MARK: - Issue #6: AI provider settings in Preferences

    /// In-memory stand-in for the macOS Keychain (issue #6): the API key
    /// round-trips through the protocol without touching the real Keychain.
    final class MockAIKeychain: AIKeychainStoring {
        private var key: String?
        var saveCalls = 0
        var deleteCalls = 0
        var failNextSave = false

        func storedAPIKey() -> String? { key }
        func saveAPIKey(_ newKey: String) throws {
            saveCalls += 1
            if failNextSave {
                failNextSave = false
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDuplicateItem))
            }
            key = newKey
        }
        func deleteAPIKey() throws {
            deleteCalls += 1
            key = nil
        }
    }

    /// Stand-in for the provider's model-list endpoint: returns canned models
    /// or an error, so no network runs inside the tests.
    final class MockAIModelFetcher: AIModelListFetching {
        var result: Result<[String], Error> = .success([])
        private(set) var calls: [(baseURL: URL, apiKey: String)] = []

        func fetchModels(baseURL: URL, apiKey: String, completion: @escaping (Result<[String], Error>) -> Void) {
            calls.append((baseURL, apiKey))
            completion(result)
        }
    }

    /// Creates an AIProviderSettings backed by a throwaway UserDefaults
    /// suite plus the given mock keychain/fetcher.
    @MainActor
    private func makeTestAISettings(keychain: MockAIKeychain = MockAIKeychain(),
                                    fetcher: MockAIModelFetcher = MockAIModelFetcher(),
                                    suite: UserDefaults? = nil) -> AIProviderSettings {
        AIProviderSettings(defaults: suite ?? UserDefaults(suiteName: "MacOSTranslatorAI-\(UUID().uuidString)")!,
                           keychain: keychain,
                           fetcher: fetcher)
    }

    /// Issue #6: each provider preset maps to its OpenAI-compatible base URL;
    /// Custom has none (the user enters any URL).
    func testAIProviderPresetBaseURLMapping() {
        XCTAssertEqual(AIProviderPreset.mistral.baseURL, "https://api.mistral.ai/v1")
        XCTAssertEqual(AIProviderPreset.openai.baseURL, "https://api.openai.com/v1")
        XCTAssertEqual(AIProviderPreset.openRouter.baseURL, "https://openrouter.ai/api/v1")
        XCTAssertNil(AIProviderPreset.custom.baseURL, "Custom must let the user enter any base URL")
        XCTAssertEqual(AIProviderPreset.allCases.map(\.displayName), ["Mistral", "OpenAI", "OpenRouter", "Custom"])
        XCTAssertEqual(AIProviderPreset.defaultPreset, .mistral)
    }

    /// Issue #6: picking a preset prefills the base URL; provider, base URL,
    /// and model persist in UserDefaults (round-trip through a fresh
    /// instance on the same suite).
    @MainActor
    func testAIProviderSettingsPersistAcrossReload() {
        let suite = UserDefaults(suiteName: "MacOSTranslatorAI-\(UUID().uuidString)")!
        let settings = makeTestAISettings(suite: suite)
        XCTAssertEqual(settings.preset, .mistral)
        XCTAssertEqual(settings.baseURLString, "https://api.mistral.ai/v1")
        settings.preset = .openRouter
        XCTAssertEqual(settings.baseURLString, "https://openrouter.ai/api/v1",
                       "A preset must prefill the base URL")
        settings.preset = .custom
        settings.baseURLString = "https://llm.example.com/v1"
        settings.model = "some-model"
        let reloaded = makeTestAISettings(suite: suite)
        XCTAssertEqual(reloaded.preset, .custom)
        XCTAssertEqual(reloaded.baseURLString, "https://llm.example.com/v1")
        XCTAssertEqual(reloaded.model, "some-model")
    }

    /// Issue #6 acceptance: the API key round-trips through the Keychain
    /// (mock) only — never UserDefaults — and survives an app relaunch.
    @MainActor
    func testAIKeychainRoundTripAndNeverInUserDefaults() {
        let keychain = MockAIKeychain()
        let suite = UserDefaults(suiteName: "MacOSTranslatorAI-\(UUID().uuidString)")!
        let settings = makeTestAISettings(keychain: keychain, suite: suite)

        XCTAssertFalse(settings.hasStoredAPIKey)
        XCTAssertFalse(settings.isConfigured, "Without a key the feature must be off")
        XCTAssertNil(keychain.storedAPIKey())

        XCTAssertTrue(settings.saveAPIKey("sk-test-123"))
        XCTAssertEqual(keychain.storedAPIKey(), "sk-test-123", "The key must be stored via the Keychain")
        XCTAssertTrue(settings.isConfigured, "With a key stored the feature counts as configured")
        XCTAssertEqual(keychain.saveCalls, 1)

        // "Relaunch": a fresh instance on the same suite + keychain sees the key.
        let reloaded = makeTestAISettings(keychain: keychain, suite: suite)
        XCTAssertTrue(reloaded.hasStoredAPIKey)
        XCTAssertEqual(reloaded.isConfigured, true)

        // The key must never land in UserDefaults.
        for (key, value) in suite.dictionaryRepresentation() where key.hasPrefix("aiProvider") {
            XCTAssertFalse(String(describing: value).contains("sk-test-123"),
                           "The API key must never be written to UserDefaults (\(key))")
        }

        settings.removeAPIKey()
        XCTAssertNil(keychain.storedAPIKey())
        XCTAssertFalse(settings.hasStoredAPIKey)
        XCTAssertFalse(settings.isConfigured, "After removing the key the feature must be off again")
    }

    /// Issue #6: an empty or whitespace-only key is not stored; a failing
    /// Keychain write reports failure and does not mark the feature on.
    @MainActor
    func testAIKeychainRejectsEmptyKeyAndFailedSave() {
        let keychain = MockAIKeychain()
        let settings = makeTestAISettings(keychain: keychain)
        XCTAssertFalse(settings.saveAPIKey(""))
        XCTAssertFalse(settings.saveAPIKey("   "))
        XCTAssertEqual(keychain.saveCalls, 0)
        XCTAssertFalse(settings.hasStoredAPIKey)

        keychain.failNextSave = true
        XCTAssertFalse(settings.saveAPIKey("sk-x"))
        XCTAssertFalse(settings.hasStoredAPIKey, "A failed Keychain write must not enable the feature")
    }

    /// Issue #6: the OpenAI-compatible /models response is parsed into sorted
    /// model IDs; malformed payloads are rejected.
    func testAIModelListParserExtractsSortedIDs() throws {
        let json = """
        {"object": "list", "data": [
          {"id": "mistral-large-latest", "object": "model"},
          {"id": "mistral-small-latest", "object": "model"},
          {"id": "codestral-latest", "object": "model", "owned_by": "mistral"}
        ]}
        """
        XCTAssertEqual(try AIModelListParser.parseModelIDs(from: Data(json.utf8)),
                       ["codestral-latest", "mistral-large-latest", "mistral-small-latest"])
        XCTAssertThrowsError(try AIModelListParser.parseModelIDs(from: Data("not json".utf8)))
        XCTAssertThrowsError(try AIModelListParser.parseModelIDs(from: Data("{\"object\":\"list\"}".utf8)),
                             "A response without a data array must be rejected")
        XCTAssertEqual(try AIModelListParser.parseModelIDs(from: Data("{\"data\":[]}".utf8)), [])
    }

    /// Issue #6: after saving provider + key, the app fetches the provider's
    /// model list (GET <base URL>/models with the key) and shows it in a
    /// dropdown; the selection persists. A failed fetch surfaces a clear error
    /// and falls back to the free-text model field.
    @MainActor
    func testAIModelFetchSuccessPopulatesDropdownAndPersistsChoice() async throws {
        let keychain = MockAIKeychain()
        let fetcher = MockAIModelFetcher()
        fetcher.result = .success(["mistral-large-latest", "mistral-small-latest"])
        let suite = UserDefaults(suiteName: "MacOSTranslatorAI-\(UUID().uuidString)")!
        let settings = makeTestAISettings(keychain: keychain, fetcher: fetcher, suite: suite)

        XCTAssertTrue(settings.saveAPIKey("sk-test"))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(fetcher.calls.count, 1, "Saving the key must load the model list")
        XCTAssertEqual(fetcher.calls.first?.baseURL, URL(string: "https://api.mistral.ai/v1"))
        XCTAssertEqual(fetcher.calls.first?.apiKey, "sk-test")
        XCTAssertEqual(settings.availableModels, ["mistral-large-latest", "mistral-small-latest"])
        XCTAssertNil(settings.modelsFetchError)
        XCTAssertEqual(settings.model, "mistral-large-latest", "The first model is preselected")

        settings.model = "mistral-small-latest"
        let reloaded = makeTestAISettings(keychain: keychain, fetcher: fetcher, suite: suite)
        XCTAssertEqual(reloaded.model, "mistral-small-latest", "The model choice must persist across relaunch")
    }

    @MainActor
    func testAIModelFetchFailureShowsErrorAndFreeTextFallback() async throws {
        let keychain = MockAIKeychain()
        let fetcher = MockAIModelFetcher()
        fetcher.result = .failure(URLError(.notConnectedToInternet))
        let settings = makeTestAISettings(keychain: keychain, fetcher: fetcher)

        XCTAssertTrue(settings.saveAPIKey("sk-wrong"))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(settings.availableModels, [], "On failure no dropdown models are offered (free-text field instead)")
        XCTAssertNotNil(settings.modelsFetchError, "A failed fetch must show a clear error")
        XCTAssertTrue(settings.modelsFetchError?.contains("Could not load the model list") == true)
        // The model is still editable as free text and persists.
        settings.model = "hand-typed-model"
        XCTAssertEqual(settings.model, "hand-typed-model")
    }

    /// Issue #6: "Reset to defaults" resets provider/base URL/model but must
    /// NOT delete the stored API key.
    @MainActor
    func testAIResetToDefaultsKeepsTheStoredAPIKey() {
        let keychain = MockAIKeychain()
        let settings = makeTestAISettings(keychain: keychain)
        XCTAssertTrue(settings.saveAPIKey("sk-keep-me"))
        settings.preset = .openai
        settings.model = "gpt-test"

        settings.resetToDefaults()
        XCTAssertEqual(settings.preset, .mistral)
        XCTAssertEqual(settings.baseURLString, "https://api.mistral.ai/v1")
        XCTAssertEqual(settings.model, "")
        XCTAssertEqual(keychain.deleteCalls, 0, "Reset must not delete the Keychain entry")
        XCTAssertEqual(keychain.storedAPIKey(), "sk-keep-me", "The stored API key must survive a reset")
        XCTAssertTrue(settings.isConfigured)
    }

    /// Issue #6 acceptance: with no key stored, no AI UI exists anywhere
    /// outside Preferences — the translator window must not reference the
    /// AI settings at all (the third pane of parent issue #5 appears only
    /// when a key exists).
    func testNoKeyMeansNoAIPaneAnywhere() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        // Issue #8 changed this contract: the translator window now references
        // the AI settings, but the AI pane must be gated on a stored key —
        // without a key no AI UI may appear anywhere.
        let translator = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(translator.contains("AIProviderSettings"),
                      "The translator window owns the (optional) AI pane (issue #8)")
        XCTAssertTrue(translator.contains("aiPane.isConfigured") && translator.contains("aiPane.showsPane"),
                      "The AI pane must be gated on a configured API key and the user's toggle — without a key no AI UI exists")
        let app = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/MacOSTranslatorApp.swift"), encoding: .utf8)
        XCTAssertFalse(app.contains("AIProviderSettings"), "The app entry point must not reference AI settings")
    }

    /// Issue #6 source guard: the Preferences "AI translation" section really
    /// offers the provider preset, base URL, masked API key with show/hide,
    /// keychain-only storage, remove-key button, model picker with free-text
    /// fallback, and the plain-language privacy note; the API key is stored
    /// via the Keychain protocol, never via UserDefaults.
    func testAIPreferencesSectionIsWired() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("Section(\"AI translation\")"), "Preferences must have an \"AI translation\" section")
        XCTAssertTrue(view.contains("Picker(\"Provider\", selection: $aiSettings.preset)"), "The provider preset dropdown must exist")
        XCTAssertTrue(view.contains("TextField(\"Base URL\", text: $aiSettings.baseURLString)"), "The base URL field must exist")
        XCTAssertTrue(view.contains("SecureField(\"API key\", text: $enteredAPIKey)"), "The API key must be a masked (secure) field")
        XCTAssertTrue(view.contains("Button(showAPIKey ? \"Hide\" : \"Show\")"), "The key must have a show/hide toggle")
        XCTAssertTrue(view.contains("Button(\"Remove key\")"), "A \"Remove key\" button must delete the key")
        XCTAssertTrue(view.contains("Button(\"Save key\")"), "A \"Save key\" button must store the key")
        XCTAssertTrue(view.contains("aiSettings.saveAPIKey(enteredAPIKey)"), "Saving must go through the keychain-backed store")
        XCTAssertTrue(view.contains("aiSettings.removeAPIKey()"), "Removing must go through the keychain-backed store")
        XCTAssertTrue(view.contains("Picker(\"Model\", selection: $aiSettings.model)"), "The model dropdown must exist")
        XCTAssertTrue(view.contains("TextField(\"Model\", text: $aiSettings.model)"), "The free-text model fallback must exist")
        XCTAssertTrue(view.contains("aiSettings.modelsFetchError"), "A failed model fetch must show a clear error")
        XCTAssertTrue(view.contains("Text(AIProviderSettings.privacyNote)"), "The privacy note must be shown")
        XCTAssertTrue(view.contains("aiSettings.resetToDefaults()"), "Reset to defaults must reset the AI provider settings")

        let settings = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AIProviderSettings.swift"), encoding: .utf8)
        XCTAssertTrue(settings.contains("AIProviderSettings.privacyNote") || settings.contains("static let privacyNote"),
                      "The privacy note must be defined in the settings model")
        XCTAssertTrue(settings.contains("\"When the AI pane is visible, the text you type is sent to the selected provider. The built-in Apple translation always stays fully offline on your Mac.\""),
                      "The privacy note must use the exact plain-language wording from the issue")
        XCTAssertTrue(settings.contains("kSecClassGenericPassword"), "The real store must use the macOS Keychain (generic password item)")
        XCTAssertFalse(settings.contains("defaults.set(key"), "The API key must never be written to UserDefaults")
        XCTAssertTrue(settings.contains("func resetToDefaults()"), "The settings model must offer a reset")
        // The reset must not touch the keychain's delete.
        let resetBody = settings.components(separatedBy: "func resetToDefaults()").dropFirst().first ?? ""
        XCTAssertFalse(resetBody.contains("deleteAPIKey"), "Reset to defaults must not delete the stored API key")
        XCTAssertTrue(settings.contains("var isConfigured: Bool { hasStoredAPIKey }"),
                      "The feature must count as configured only when a key exists in the Keychain")
    }

    // MARK: - Issue #7: AI service layer (prompts, JSON parsing, debounce, errors)

    /// Mock transport: records every request and lets the test answer manually,
    /// so no network runs inside the tests.
    final class MockAITransportTask: AITransportTask, @unchecked Sendable {
        private(set) var cancelCalls = 0
        func cancel() { cancelCalls += 1 }
    }

    final class MockAITransport: AITransport, @unchecked Sendable {
        private(set) var requests: [URLRequest] = []
        private(set) var tasks: [MockAITransportTask] = []
        private(set) var completions: [@Sendable (Data?, URLResponse?, Error?) -> Void] = []

        func dataTask(with request: URLRequest,
                      completion: @escaping @Sendable (Data?, URLResponse?, Error?) -> Void) -> AITransportTask {
            requests.append(request)
            let task = MockAITransportTask()
            tasks.append(task)
            completions.append(completion)
            return task
        }

        func respondLast(data: Data?, response: URLResponse?, error: Error?) {
            completions.last?(data, response, error)
        }
    }

    /// Mock AI service for the debounce/cancel tests.
    final class MockAIService: AITranslationServing, @unchecked Sendable {
        private(set) var calls: [(text: String, source: String?, target: String)] = []
        private(set) var cancelCalls = 0
        var result: Result<AITranslationResult, AITranslationError> = .success(.sentence(casual: "hi", professional: "greetings"))

        func translate(text: String,
                       from sourceLanguage: String?,
                       to targetLanguage: String,
                       completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void) {
            calls.append((text, sourceLanguage, targetLanguage))
            completion(result)
        }

        func cancelInFlight() { cancelCalls += 1 }
    }

    /// Box for capturing an async completion result in tests.
    private final class ResultBox: @unchecked Sendable {
        var result: Result<AITranslationResult, AITranslationError>?
    }

    private func httpResponse(status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://api.mistral.ai/v1/chat/completions")!,
                        statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    private func chatResponseData(content: String) -> Data {
        // swiftlint:disable:next force_try
        try! JSONSerialization.data(withJSONObject: ["choices": [["message": ["role": "assistant", "content": content]]]])
    }

    /// Issue #7: the mode rule — 1-2 whitespace-separated words (after
    /// trimming) means word mode, anything else sentence mode.
    func testAIWordVsSentenceModeRule() {
        XCTAssertEqual(AITranslationMode.mode(for: "Hello"), .word)
        XCTAssertEqual(AITranslationMode.mode(for: "hello world"), .word)
        XCTAssertEqual(AITranslationMode.mode(for: "  hello   world  "), .word, "extra whitespace must not count as words")
        XCTAssertEqual(AITranslationMode.mode(for: "one two three"), .sentence)
        XCTAssertEqual(AITranslationMode.mode(for: "The quick brown fox"), .sentence)
        XCTAssertEqual(AITranslationMode.mode(for: ""), .sentence)
    }

    /// Issue #7: the word-mode prompt contains the source language (detected
    /// or "auto"), the target language, and the text, and asks for a JSON
    /// array of {"translation", "usage"} alternatives — with no
    /// casual/professional split. The sentence-mode prompt asks for
    /// {"casual", "professional"}.
    func testAIPromptsContainLanguagesTextAndTheRightJSONShape() {
        let word = AIPromptBuilder.wordModePrompt(sourceLanguage: "auto", targetLanguage: "English", text: "Haus")
        XCTAssertTrue(word.contains("auto"), "word prompt must include the source language (\"auto\" when undetected)")
        XCTAssertTrue(word.contains("English"))
        XCTAssertTrue(word.contains("Haus"))
        XCTAssertTrue(word.contains("\"translation\"") && word.contains("\"usage\""),
                      "word mode must ask for [{\"translation\", \"usage\"}] alternatives")
        XCTAssertTrue(word.contains("JSON only"), "the prompt must instruct JSON-only answers")
        XCTAssertFalse(word.contains("\"casual\"") || word.contains("\"professional\""),
                       "word mode must not have a casual/professional split")

        let detected = AIPromptBuilder.wordModePrompt(sourceLanguage: "German", targetLanguage: "English", text: "Haus")
        XCTAssertTrue(detected.contains("German"), "word prompt must include the detected source language")

        let sentence = AIPromptBuilder.sentenceModePrompt(sourceLanguage: "German", targetLanguage: "English", text: "Wie geht es dir?")
        XCTAssertTrue(sentence.contains("German") && sentence.contains("English") && sentence.contains("Wie geht es dir?"))
        XCTAssertTrue(sentence.contains("\"casual\"") && sentence.contains("\"professional\""),
                      "sentence mode must ask for {\"casual\", \"professional\"}")
        XCTAssertTrue(sentence.contains("JSON only"))
    }

    /// Issue #10: the prompt builder has a same-language "optimize" branch.
    /// Word mode with source == target asks for alternative wordings in the
    /// same language (JSON shape unchanged); sentence mode asks for polished
    /// casual/professional versions. Different languages keep the translate prompts.
    func testAIPromptsHaveSameLanguageOptimizeBranch() {
        let word = AIPromptBuilder.wordModePrompt(sourceLanguage: "English", targetLanguage: "English", text: "Done")
        XCTAssertTrue(word.contains("English") && word.contains("Done"))
        XCTAssertTrue(word.contains("do NOT translate"), "same-language word mode must not ask for a translation")
        XCTAssertTrue(word.contains("alternative wordings") || word.contains("synonyms"),
                      "same-language word mode must ask for wording options / synonyms")
        XCTAssertTrue(word.contains("\"translation\"") && word.contains("\"usage\""),
                      "the JSON shape must stay [{\"translation\", \"usage\"}] so parsing is unchanged")
        XCTAssertTrue(word.contains("JSON only"))
        XCTAssertFalse(word.contains("into English"), "the optimize prompt must not say \"translate into English\"")

        let sentence = AIPromptBuilder.sentenceModePrompt(sourceLanguage: "English", targetLanguage: "English", text: "their going to the store")
        XCTAssertTrue(sentence.contains("English") && sentence.contains("their going to the store"))
        XCTAssertTrue(sentence.contains("Improve") && sentence.contains("Do NOT translate"),
                      "same-language sentence mode must ask to improve the text, not translate it")
        XCTAssertTrue(sentence.contains("\"casual\"") && sentence.contains("\"professional\""),
                      "the JSON shape must stay {\"casual\", \"professional\"} so parsing is unchanged")
        XCTAssertTrue(sentence.contains("JSON only"))

        // Different languages still produce the translate prompts (unchanged).
        let wordTranslate = AIPromptBuilder.wordModePrompt(sourceLanguage: "German", targetLanguage: "English", text: "Haus")
        XCTAssertTrue(wordTranslate.contains("Translate"), "different languages must keep the translate prompt")
        let sentenceTranslate = AIPromptBuilder.sentenceModePrompt(sourceLanguage: "German", targetLanguage: "English", text: "Hallo")
        XCTAssertTrue(sentenceTranslate.contains("Translate"), "different languages must keep the translate prompt")
    }

    /// Issue #10: the real service sends the optimize prompt when source and
    /// target language names match (and the translate prompt when they differ).
    func testAIRequestUsesOptimizePromptForSameLanguage() async {
        let keychain = MockAIKeychain()
        try? keychain.saveAPIKey("test-key-123")
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "mistral-small",
                                                     keyStore: keychain,
                                                     transport: transport)
        let box = ResultBox()
        // Same language on both sides -> optimize prompt.
        service.translate(text: "their going to the store", from: "English", to: "English") { box.result = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(transport.requests.count, 1)
        let body = try? JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any]
        let messages = body?["messages"] as? [[String: Any]]
        let systemPrompt = messages?.first?["content"] as? String ?? ""
        XCTAssertTrue(systemPrompt.contains("Improve") && systemPrompt.contains("Do NOT translate"),
                      "same-language input must produce the optimize prompt")
        XCTAssertTrue(systemPrompt.contains("their going to the store"))
        XCTAssertFalse(systemPrompt.contains("into English"))
        // The answer still parses with the unchanged JSON shapes.
        transport.respondLast(data: chatResponseData(content: #"{"casual": "they're going to the store", "professional": "They are going to the store"}"#),
                              response: httpResponse(status: 200), error: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(box.result, .success(.sentence(casual: "they're going to the store", professional: "They are going to the store")))

        // Different languages -> translate prompt (unchanged).
        let box2 = ResultBox()
        service.translate(text: "Haus", from: "German", to: "English") { box2.result = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let body2 = try? JSONSerialization.jsonObject(with: transport.requests[1].httpBody ?? Data()) as? [String: Any]
        let prompt2 = (body2?["messages"] as? [[String: Any]])?.first?["content"] as? String ?? ""
        XCTAssertTrue(prompt2.contains("Translate") && prompt2.contains("into English"))
    }

    /// Issue #10: the AI pane's mode indicator shows the language pair and
    /// "optimize" when source == target.
    @MainActor
    func testAIPaneModeIndicatorShowsOptimizeForSameLanguage() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let pane = makeTestAIPane(keychain: keychain, service: MockAIService())
        pane.update(sourceText: "Hello world", sourceLanguage: .english, targetLanguage: .german)
        XCTAssertFalse(pane.isSameLanguage)
        XCTAssertEqual(pane.modeIndicator, "EN → DE")
        pane.update(sourceText: "Hello world", sourceLanguage: .english, targetLanguage: .english)
        XCTAssertTrue(pane.isSameLanguage, "source == target must be detected")
        XCTAssertEqual(pane.modeIndicator, "EN → EN · optimize", "the header must indicate the optimize mode")
    }

    /// Issue #7: JSON parsing for word mode — a chat-completions response whose
    /// content is a JSON array of alternatives parses into word alternatives.
    func testAIParserParsesWordModeArray() throws {
        let content = #"[{"translation": "house", "usage": "standard"}, {"translation": "home", "usage": "more personal, informal"}]"#
        let expected: AITranslationResult = .wordAlternatives([
            AIWordAlternative(translation: "house", usage: "standard"),
            AIWordAlternative(translation: "home", usage: "more personal, informal"),
        ])
        XCTAssertEqual(try AITranslationParser.parseContent(content, mode: .word), expected)
        XCTAssertEqual(try AITranslationParser.parseResponse(data: chatResponseData(content: content), mode: .word), expected,
                       "parsing must go through the chat-completions envelope (choices[0].message.content)")
    }

    /// Issue #7: JSON parsing for sentence mode.
    func testAIParserParsesSentenceModeObject() throws {
        let content = #"{"casual": "Hi there", "professional": "Dear Sir or Madam"}"#
        let expected: AITranslationResult = .sentence(casual: "Hi there", professional: "Dear Sir or Madam")
        XCTAssertEqual(try AITranslationParser.parseContent(content, mode: .sentence), expected)
        XCTAssertEqual(try AITranslationParser.parseResponse(data: chatResponseData(content: content), mode: .sentence), expected)
    }

    /// Issue #7: defensive parsing — surrounding whitespace and a markdown code
    /// fence around the JSON are tolerated.
    func testAIParserStripsWhitespaceAndCodeFences() throws {
        let fenced = "```json\n[{\"translation\": \"house\", \"usage\": \"standard\"}]\n```"
        XCTAssertEqual(try AITranslationParser.parseContent(fenced, mode: .word),
                       .wordAlternatives([AIWordAlternative(translation: "house", usage: "standard")]))
        let padded = "  \n {\"casual\": \"hey\", \"professional\": \"hello\"} \n "
        XCTAssertEqual(try AITranslationParser.parseContent(padded, mode: .sentence),
                       .sentence(casual: "hey", professional: "hello"))
    }

    /// Issue #7: an unparseable answer must throw the generic error state —
    /// never crash.
    func testAIParserRejectsUnparseableAnswers() {
        for bad in ["not json at all", "[]", #"[{"usage": "no translation field"}]"#, #"[{"translation": "", "usage": "empty"}]"#] {
            XCTAssertThrowsError(try AITranslationParser.parseContent(bad, mode: .word)) { error in
                XCTAssertEqual(error as? AITranslationError, .unparseableResponse, "\"\(bad)\" must map to the generic unparseable error")
            }
        }
        for bad in ["not json", #"["an","array"]"#, #"{"casual": "only one field"}"#] {
            XCTAssertThrowsError(try AITranslationParser.parseContent(bad, mode: .sentence)) { error in
                XCTAssertEqual(error as? AITranslationError, .unparseableResponse)
            }
        }
        XCTAssertThrowsError(try AITranslationParser.parseResponse(data: Data("garbage".utf8), mode: .sentence)) { error in
            XCTAssertEqual(error as? AITranslationError, .unparseableResponse)
        }
    }

    // MARK: - Issue #12: tolerant word-mode parsing + strict-JSON request

    /// Issue #12: word-mode answers where the model wrapped the alternatives
    /// array in an object under a common key parse correctly (also behind a
    /// markdown code fence); a single alternative wrapped in a bare object works too.
    func testAIParserWordModeToleratesArrayWrappedInObject() throws {
        let expected: AITranslationResult = .wordAlternatives([
            AIWordAlternative(translation: "why", usage: "neutral"),
            AIWordAlternative(translation: "how come", usage: "informal"),
        ])
        for key in ["alternatives", "translations", "options", "words", "results"] {
            let content = "{\"\(key)\": [{\"translation\": \"why\", \"usage\": \"neutral\"}, {\"translation\": \"how come\", \"usage\": \"informal\"}]}"
            XCTAssertEqual(try AITranslationParser.parseContent(content, mode: .word), expected,
                           "array wrapped under \"\(key)\" must parse")
        }
        let fenced = "```json\n{\"alternatives\": [{\"translation\": \"why\", \"usage\": \"neutral\"}, {\"translation\": \"how come\", \"usage\": \"informal\"}]}\n```"
        XCTAssertEqual(try AITranslationParser.parseContent(fenced, mode: .word), expected,
                       "a fenced object wrapping the array must parse")
        XCTAssertEqual(try AITranslationParser.parseContent(#"{"translation": "why", "usage": "neutral"}"#, mode: .word),
                       .wordAlternatives([AIWordAlternative(translation: "why", usage: "neutral")]),
                       "a single alternative wrapped in a bare object must parse")
    }

    /// Issue #12: entries may carry the wording under "word"/"text"/"alternative"
    /// and the usage note under "note"/"context"/"nuance" (keys case-insensitive);
    /// invalid entries are skipped, not fatal.
    func testAIParserWordModeToleratesAlternateKeyNamesAndSkipsInvalidEntries() throws {
        let content = #"[{"word": "why", "note": "neutral"}, {"text": "how come", "context": "informal"}, {"alternative": "what for", "nuance": "curious"}, {"usage": "no wording"}, {"translation": "   "}, 42, "nope"]"#
        XCTAssertEqual(try AITranslationParser.parseContent(content, mode: .word),
                       .wordAlternatives([
                           AIWordAlternative(translation: "why", usage: "neutral"),
                           AIWordAlternative(translation: "how come", usage: "informal"),
                           AIWordAlternative(translation: "what for", usage: "curious"),
                       ]),
                       "alternate key names must work and invalid entries must be skipped")
        XCTAssertEqual(try AITranslationParser.parseContent(#"{"Alternatives": [{"Translation": "why", "Usage": "neutral"}]}"#, mode: .word),
                       .wordAlternatives([AIWordAlternative(translation: "why", usage: "neutral")]),
                       "key matching must be case-insensitive")
    }

    /// Issue #12: truly unusable word-mode answers still map to the existing
    /// red "could not be understood" error — wrapped but empty, object without
    /// an array, or plain garbage — and never crash.
    func testAIParserWordModeStillRejectsUnusableAnswers() {
        for bad in [#"{"alternatives": []}"#, #"{"alternatives": [{"usage": "no wording"}, 7]}"#, #"{"something": 1}"#, "[]", "42", #""just a string""#, "not json"] {
            XCTAssertThrowsError(try AITranslationParser.parseContent(bad, mode: .word)) { error in
                XCTAssertEqual(error as? AITranslationError, .unparseableResponse, "\(bad) must map to the generic unparseable error")
            }
        }
    }

    /// Issue #12: sentence mode keeps its {"casual", "professional"} contract
    /// (only light key-case tolerance added) and still rejects anything else.
    func testAIParserSentenceModeKeepsContractWithLightTolerance() throws {
        XCTAssertEqual(try AITranslationParser.parseContent(#"{"Casual": "hey", "Professional": "hello"}"#, mode: .sentence),
                       .sentence(casual: "hey", professional: "hello"))
        for bad in [#"{"casual": "only one field"}"#, #"["an","array"]"#, #"{"alternatives": []}"#] {
            XCTAssertThrowsError(try AITranslationParser.parseContent(bad, mode: .sentence)) { error in
                XCTAssertEqual(error as? AITranslationError, .unparseableResponse, "the sentence-mode contract must not change")
            }
        }
    }

    /// Issue #12: a messy word-mode answer parses end-to-end through the real
    /// service (mock transport), so the pane shows alternatives, not the red error.
    func testAIWordModeWrappedAnswerParsesThroughTheService() async {
        let keychain = MockAIKeychain()
        try? keychain.saveAPIKey("test-key-123")
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "mistral-small", keyStore: keychain, transport: transport)
        let box = ResultBox()
        service.translate(text: "warum", from: "German", to: "English") { box.result = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(transport.requests.count, 1)
        transport.respondLast(data: chatResponseData(content: #"{"alternatives": [{"translation": "why", "usage": "neutral"}, {"word": "how come", "note": "informal"}]}"#),
                              response: httpResponse(status: 200), error: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(box.result, .success(.wordAlternatives([
            AIWordAlternative(translation: "why", usage: "neutral"),
            AIWordAlternative(translation: "how come", usage: "informal"),
        ])))
    }

    /// Issue #12: the chat-completions request body asks the provider for strict
    /// JSON via response_format {"type": "json_object"}.
    func testAIRequestBodyAsksForStrictJSON() async {
        let keychain = MockAIKeychain()
        try? keychain.saveAPIKey("test-key-123")
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "mistral-small", keyStore: keychain, transport: transport)
        service.translate(text: "warum", from: "German", to: "English") { _ in }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(transport.requests.count, 1)
        let body = try? JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any]
        let responseFormat = body?["response_format"] as? [String: Any]
        XCTAssertEqual(responseFormat?["type"] as? String, "json_object",
                       "the request must ask the provider for strict JSON")
    }

    /// Issue #12 source-level guard: the service really requests strict JSON and
    /// the parser really is tolerant (container keys + alternate entry keys),
    /// while request/response bodies (user text) are still never logged.
    func testAIWordModeToleranceAndStrictJSONAreWiredSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let service = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AITranslationService.swift"), encoding: .utf8)
        XCTAssertTrue(service.contains("\"response_format\": [\"type\": \"json_object\"]"),
                      "the request body must include response_format json_object")
        XCTAssertTrue(service.contains("wordArrayContainerKeys") && service.contains("\"alternatives\""),
                      "the parser must look for the array under common container keys")
        XCTAssertTrue(service.contains("wordTranslationKeys") && service.contains("\"alternative\""),
                      "the parser must accept alternate wording keys")
        XCTAssertTrue(service.contains("wordUsageKeys") && service.contains("\"nuance\""),
                      "the parser must accept alternate usage-note keys")
        XCTAssertFalse(service.contains("print(") || service.contains("NSLog("),
                       "request/response bodies (they contain user text) must never be logged")
    }

    /// Issue #7: error mapping — 401/403 -> invalid API key, no connection ->
    /// no internet connection, 429 -> rate limit, anything else -> generic
    /// failure, and a 200 with unparseable content -> generic error state.
    func testAIErrorMapping() {
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: httpResponse(status: 401), error: nil, mode: .sentence),
                       .failure(.invalidAPIKey))
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: httpResponse(status: 403), error: nil, mode: .sentence),
                       .failure(.invalidAPIKey))
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: httpResponse(status: 429), error: nil, mode: .sentence),
                       .failure(.rateLimitReached))
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: httpResponse(status: 500), error: nil, mode: .sentence),
                       .failure(.requestFailed))
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: nil, error: URLError(.notConnectedToInternet), mode: .sentence),
                       .failure(.noConnection))
        XCTAssertEqual(AIResponseHandler.handle(data: nil, response: nil, error: URLError(.timedOut), mode: .sentence),
                       .failure(.noConnection))
        XCTAssertEqual(AIResponseHandler.handle(data: Data("garbage".utf8), response: httpResponse(status: 200), error: nil, mode: .sentence),
                       .failure(.unparseableResponse))
        XCTAssertEqual(AIResponseHandler.handle(data: chatResponseData(content: #"{"casual": "hey", "professional": "hello"}"#),
                                                response: httpResponse(status: 200), error: nil, mode: .sentence),
                       .success(.sentence(casual: "hey", professional: "hello")))
    }

    /// Issue #7: without a key in the Keychain no request is made at all — the
    /// completion gets the "no API key" error and the transport stays untouched.
    func testAINoKeyMeansNoRequestAtAll() async {
        let keychain = MockAIKeychain() // no key stored
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "mistral-small",
                                                     keyStore: keychain,
                                                     transport: transport)
        let box = ResultBox()
        service.translate(text: "Haus", from: "German", to: "English") { box.result = $0 }
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(box.result, .failure(.noAPIKey))
        XCTAssertTrue(transport.requests.isEmpty, "no key -> no request at all")
    }

    /// Issue #7: with a key, the request goes to <base URL>/chat/completions
    /// with the Keychain key as bearer token, the configured model, and the
    /// right prompt; the response is parsed per the mode rule.
    func testAIRequestUsesKeychainKeyModelAndPrompt() async {
        let keychain = MockAIKeychain()
        try? keychain.saveAPIKey("test-key-123")
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "mistral-small",
                                                     keyStore: keychain,
                                                     transport: transport)
        let box = ResultBox()
        service.translate(text: "Haus", from: "German", to: "English") { box.result = $0 }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(transport.requests.count, 1)
        let request = transport.requests[0]
        XCTAssertEqual(request.url?.absoluteString, "https://api.mistral.ai/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key-123",
                       "the Authorization header must carry the Keychain-stored key")
        let body = try? JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any]
        XCTAssertEqual(body?["model"] as? String, "mistral-small")
        let messages = body?["messages"] as? [[String: Any]]
        XCTAssertEqual(messages?.first?["role"] as? String, "system")
        let systemPrompt = messages?.first?["content"] as? String ?? ""
        XCTAssertTrue(systemPrompt.contains("German") && systemPrompt.contains("English") && systemPrompt.contains("Haus"))
        XCTAssertTrue(systemPrompt.contains("\"translation\""), "\"Haus\" is one word -> word-mode prompt")
        XCTAssertEqual(messages?.last?["content"] as? String, "Haus")

        transport.respondLast(data: chatResponseData(content: #"[{"translation": "house", "usage": "standard"}]"#),
                              response: httpResponse(status: 200), error: nil)
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(box.result, .success(.wordAlternatives([AIWordAlternative(translation: "house", usage: "standard")])))
    }

    /// Issue #7: cancelInFlight cancels the in-flight URLSession task.
    func testAICancelInFlightCancelsTheRequest() async {
        let keychain = MockAIKeychain()
        try? keychain.saveAPIKey("test-key-123")
        let transport = MockAITransport()
        let service = URLSessionAITranslationService(baseURL: URL(string: "https://api.mistral.ai/v1")!,
                                                     model: "m", keyStore: keychain, transport: transport)
        service.translate(text: "Hello world, how are you?", from: nil, to: "German") { _ in }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(transport.tasks.count, 1)
        XCTAssertEqual(transport.tasks[0].cancelCalls, 0)
        service.cancelInFlight()
        XCTAssertEqual(transport.tasks[0].cancelCalls, 1, "cancel must reach the URLSession task")
    }

    /// Issue #7: the debounce fires ~once after typing stops, and every text
    /// change cancels the in-flight request first.
    func testAIDebounceFiresOnceAndCancelsInFlightOnTextChange() async throws {
        let mock = MockAIService()
        let debounced = DebouncedAITranslationService(service: mock, delay: 0.15)
        let box = ResultBox()
        debounced.translate(text: "h", from: nil, to: "English") { box.result = $0 }
        debounced.translate(text: "he", from: nil, to: "English") { box.result = $0 }
        debounced.translate(text: "hello", from: nil, to: "English") { box.result = $0 }
        XCTAssertEqual(mock.cancelCalls, 3, "each text change must cancel the in-flight request")
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertEqual(mock.calls.count, 1, "rapid typing must collapse into a single request")
        XCTAssertEqual(mock.calls[0].text, "hello")
        XCTAssertEqual(box.result, mock.result)
    }

    /// Issue #7: cancelling the debounced service prevents the pending request.
    func testAIDebounceCancelPreventsTheRequest() async throws {
        let mock = MockAIService()
        let debounced = DebouncedAITranslationService(service: mock, delay: 0.15)
        debounced.translate(text: "hello", from: nil, to: "English") { _ in }
        debounced.cancelInFlight()
        try await Task.sleep(nanoseconds: 400_000_000)
        XCTAssertTrue(mock.calls.isEmpty)
        XCTAssertEqual(mock.cancelCalls, 2, "one cancel from the text change, one from the explicit cancel")
    }

    /// Issue #7 source-level guard: the API key is only ever read from the
    /// Keychain — never from UserDefaults, never hardcoded, never logged — and
    /// the built-in Apple translation path does not reference the AI service.
    func testAIKeyIsReadOnlyFromTheKeychainSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let service = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AITranslationService.swift"), encoding: .utf8)
        XCTAssertTrue(service.contains("keyStore.storedAPIKey()"),
                      "the API key must be read from the Keychain-backed store")
        XCTAssertFalse(service.contains("UserDefaults(") || service.contains("forKey:"),
                       "the AI service must never read the key (or anything else) from UserDefaults")
        XCTAssertFalse(service.contains("print(") || service.contains("NSLog("),
                       "the key or the Authorization header must never be logged")
        XCTAssertFalse(service.contains("\"sk-") && service.contains("= \"sk-"),
                       "no hardcoded API key literal")
        XCTAssertTrue(service.contains("forHTTPHeaderField: \"Authorization\""),
                      "the key must be sent as the Authorization header")

        let viewModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorViewModel.swift"), encoding: .utf8)
        let appleService = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslationService.swift"), encoding: .utf8)
        XCTAssertFalse(viewModel.contains("AITranslation") || appleService.contains("AITranslation"),
                       "the built-in Apple translation must be completely unaffected by (and independent of) the AI service")
    }

    // MARK: - Issue #8: third AI pane in the translator window

    /// Mock AI service whose completions the test triggers by hand, so stale
    /// answers can be delivered out of order.
    final class ManualMockAIService: AITranslationServing, @unchecked Sendable {
        private(set) var calls: [(text: String, source: String?, target: String)] = []
        private(set) var completions: [@Sendable (Result<AITranslationResult, AITranslationError>) -> Void] = []
        private(set) var cancelCalls = 0

        func translate(text: String,
                       from sourceLanguage: String?,
                       to targetLanguage: String,
                       completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void) {
            calls.append((text, sourceLanguage, targetLanguage))
            completions.append(completion)
        }

        func cancelInFlight() { cancelCalls += 1 }
    }

    /// Creates an AIPaneViewModel backed by a throwaway UserDefaults suite, a
    /// mock Keychain, a mock clipboard, and the given mock AI service.
    @MainActor
    private func makeTestAIPane(keychain: MockAIKeychain = MockAIKeychain(),
                                service: any AITranslationServing,
                                clipboard: MockClipboardWriter = MockClipboardWriter()) -> AIPaneViewModel {
        AIPaneViewModel(aiSettings: makeTestAISettings(keychain: keychain),
                        preferences: makeTestPreferences(),
                        clipboard: clipboard,
                        service: service)
    }

    /// Issue #8: the pane is shown only when an API key is stored AND the
    /// user's toggle is on; the toggle defaults to on.
    @MainActor
    func testAIPaneVisibilityRequiresKeyAndToggle() {
        let keychain = MockAIKeychain()
        let pane = makeTestAIPane(keychain: keychain, service: MockAIService())
        XCTAssertFalse(pane.isConfigured)
        XCTAssertFalse(pane.showsPane, "no key -> the pane is never shown, even with the toggle on")
        XCTAssertTrue(pane.preferences.aiPaneVisible, "the show/hide toggle defaults to on")

        try? keychain.saveAPIKey("sk-test")
        pane.aiSettings.refreshHasStoredAPIKey()
        XCTAssertTrue(pane.isConfigured)
        XCTAssertTrue(pane.showsPane, "key stored + toggle on -> pane shown")

        pane.togglePane()
        XCTAssertFalse(pane.preferences.aiPaneVisible)
        XCTAssertFalse(pane.showsPane, "toggle off hides the pane even with a key")
    }

    /// Issue #8: the show/hide choice is persisted (survives a relaunch) and
    /// "Reset to defaults" leaves it unchanged, like launch at login.
    @MainActor
    func testAIPaneTogglePersistsAcrossReload() {
        let suite = UserDefaults(suiteName: "MacOSTranslatorAIPane-\(UUID().uuidString)")!
        let preferences = Preferences(defaults: suite)
        XCTAssertTrue(preferences.aiPaneVisible, "default: the AI pane is on")
        preferences.aiPaneVisible = false
        let reloaded = Preferences(defaults: suite)
        XCTAssertFalse(reloaded.aiPaneVisible, "the toggle must survive a relaunch")
        preferences.resetToDefaults()
        XCTAssertFalse(preferences.aiPaneVisible,
                       "Reset to defaults must leave the AI pane toggle unchanged")
    }

    /// Issue #8: changing the inputs sends a request with the text and the
    /// language names, shows a loading state, and stores the answer.
    @MainActor
    func testAIPaneRequestsOnInputChangeAndStoresResult() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = MockAIService()
        service.result = .success(.sentence(casual: "Hi", professional: "Dear Sir or Madam"))
        let pane = makeTestAIPane(keychain: keychain, service: service)

        pane.update(sourceText: "Hello world, how are you?", sourceLanguage: .english, targetLanguage: .german)
        XCTAssertTrue(pane.isLoading, "a loading indicator must show while waiting")
        XCTAssertEqual(service.calls.count, 1)
        XCTAssertEqual(service.calls[0].text, "Hello world, how are you?")
        XCTAssertEqual(service.calls[0].source, "English")
        XCTAssertEqual(service.calls[0].target, "German")
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertFalse(pane.isLoading)
        XCTAssertEqual(pane.result, .sentence(casual: "Hi", professional: "Dear Sir or Madam"))
        XCTAssertNil(pane.errorMessage)
    }

    /// Issue #8: an empty source clears the pane immediately and sends no
    /// request (and cancels any in-flight one).
    @MainActor
    func testAIPaneEmptySourceClearsAndSendsNothing() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = MockAIService()
        let pane = makeTestAIPane(keychain: keychain, service: service)
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNotNil(pane.result)

        pane.update(sourceText: "   ", sourceLanguage: .german, targetLanguage: .english)
        XCTAssertEqual(service.calls.count, 1, "empty source must not send a request")
        XCTAssertEqual(service.cancelCalls, 2, "each update cancels the in-flight request first")
        XCTAssertNil(pane.result)
        XCTAssertNil(pane.errorMessage)
        XCTAssertFalse(pane.isLoading)
    }

    /// Issue #8: a hidden pane (no key) never sends requests.
    @MainActor
    func testAIPaneHiddenSendsNoRequests() {
        let service = MockAIService()
        let pane = makeTestAIPane(service: service) // no key stored
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        XCTAssertTrue(service.calls.isEmpty)
        XCTAssertFalse(pane.isLoading)
        XCTAssertNil(pane.result)
    }

    /// Issue #8: an AI error shows the service layer's plain-language message
    /// in the pane and clears the previous answer.
    @MainActor
    func testAIPaneErrorShowsPlainMessage() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = MockAIService()
        service.result = .failure(.invalidAPIKey)
        let pane = makeTestAIPane(keychain: keychain, service: service)
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertNil(pane.result)
        XCTAssertEqual(pane.errorMessage, (AITranslationError.invalidAPIKey as LocalizedError).errorDescription)
        XCTAssertFalse(pane.isLoading)
    }

    /// Issue #8: a late answer for an older request is dropped, so the pane
    /// never shows a stale result after the text changed.
    @MainActor
    func testAIPaneStaleResponseIsDropped() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = ManualMockAIService()
        let pane = makeTestAIPane(keychain: keychain, service: service)
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        pane.update(sourceText: "Hallo Welt", sourceLanguage: .german, targetLanguage: .english)
        XCTAssertEqual(service.calls.count, 2)

        // The answer for the FIRST request arrives last — it must be dropped.
        service.completions[1](.success(.sentence(casual: "new", professional: "new formal")))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(pane.result, .sentence(casual: "new", professional: "new formal"))
        service.completions[0](.success(.sentence(casual: "stale", professional: "stale formal")))
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(pane.result, .sentence(casual: "new", professional: "new formal"),
                       "a stale answer must not overwrite the newer one")
    }

    /// Issue #8: sentence mode maps to two stacked labeled sections, Casual
    /// and Professional, each with its own copy target.
    @MainActor
    func testAIPaneSentenceModeSections() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = MockAIService()
        service.result = .success(.sentence(casual: "Hi there", professional: "Dear Sir or Madam"))
        let pane = makeTestAIPane(keychain: keychain, service: service)
        pane.update(sourceText: "Hello, how are you?", sourceLanguage: .english, targetLanguage: .german)
        try await Task.sleep(nanoseconds: 200_000_000)
        let sections = pane.sections
        XCTAssertEqual(sections.map(\.label), ["Casual", "Professional"])
        XCTAssertEqual(sections.map(\.text), ["Hi there", "Dear Sir or Madam"])
        XCTAssertEqual(sections.map(\.copyTarget), [.casual, .professional])
        XCTAssertTrue(sections.allSatisfy { $0.usage == nil })
    }

    /// Issue #8/#9: word mode (1-2 words) maps to a list of alternatives; each
    /// row renders as one inline line "N. Translation — usage note".
    @MainActor
    func testAIPaneWordModeAlternativeRows() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let service = MockAIService()
        service.result = .success(.wordAlternatives([
            AIWordAlternative(translation: "house", usage: "standard"),
            AIWordAlternative(translation: "home", usage: "more personal, informal"),
        ]))
        let pane = makeTestAIPane(keychain: keychain, service: service)
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        try await Task.sleep(nanoseconds: 200_000_000)
        let sections = pane.sections
        XCTAssertEqual(sections.map(\.text), ["house", "home"])
        XCTAssertEqual(sections.map(\.usage), ["standard", "more personal, informal"])
        XCTAssertEqual(sections.map(\.copyTarget), [.alternative(0), .alternative(1)])
        // Issue #9: the usage note is part of the same inline line.
        XCTAssertTrue(sections.allSatisfy(\.isWordAlternative))
        XCTAssertEqual(sections.map(\.inlineLine), ["1. house — standard", "2. home — more personal, informal"])
    }

    /// Issue #9: the inline line of a word alternative without a usage note is
    /// just "N. Translation" (no trailing dash), and sentence-mode sections are
    /// not word alternatives.
    func testAIPaneInlineLineFormatting() {
        let word = AIPaneDisplaySection(id: "alternative-0", label: "1.", text: "Done",
                                       usage: "general", copyTarget: .alternative(0))
        XCTAssertEqual(word.inlineLine, "1. Done — general")
        XCTAssertTrue(word.isWordAlternative)
        let wordNoNote = AIPaneDisplaySection(id: "alternative-1", label: "2.", text: "Finished",
                                              usage: nil, copyTarget: .alternative(1))
        XCTAssertEqual(wordNoNote.inlineLine, "2. Finished", "no usage note means no dash")
        let sentence = AIPaneDisplaySection(id: "casual", label: "Casual", text: "Hi",
                                            usage: nil, copyTarget: .casual)
        XCTAssertFalse(sentence.isWordAlternative)
        XCTAssertEqual(sentence.inlineLine, "Casual Hi")
    }

    /// Issue #9 source-level guard: the AI pane renders a word-mode alternative
    /// as one inline line (number + translation + usage note) with the Copy
    /// button on the same row, while sentence-mode sections keep their stacked
    /// label/text layout.
    func testAIPaneWordAlternativesRenderInline() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("if section.isWordAlternative"), "word-mode alternatives must be rendered inline")
        XCTAssertTrue(view.contains("Text(section.inlineLine)"), "the inline line (N. Translation — usage note) must be shown")
        let paneModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AIPaneViewModel.swift"), encoding: .utf8)
        XCTAssertTrue(paneModel.contains("var inlineLine: String"), "the inline line must be built in the pane view model")
        XCTAssertTrue(paneModel.contains("\" — \\(usage)\""), "the usage note must follow the translation after an em dash on the same line")
    }

    /// Issue #8: each section's Copy button puts exactly that part on the
    /// clipboard.
    @MainActor
    func testAIPaneCopyWritesTheSectionText() async throws {
        let keychain = MockAIKeychain()
        try keychain.saveAPIKey("sk-test")
        let clipboard = MockClipboardWriter()
        let service = MockAIService()
        service.result = .success(.sentence(casual: "Hi", professional: "Dear Sir or Madam"))
        let pane = makeTestAIPane(keychain: keychain, service: service, clipboard: clipboard)
        pane.update(sourceText: "Hello", sourceLanguage: .english, targetLanguage: .german)
        try await Task.sleep(nanoseconds: 200_000_000)

        pane.copy(.casual)
        XCTAssertEqual(clipboard.copied, ["Hi"])
        XCTAssertEqual(pane.copiedTarget, .casual)
        pane.copy(.professional)
        XCTAssertEqual(clipboard.copied, ["Hi", "Dear Sir or Madam"])

        // Word mode: copying an alternative copies the translation, not the note.
        service.result = .success(.wordAlternatives([AIWordAlternative(translation: "house", usage: "standard")]))
        pane.update(sourceText: "Haus", sourceLanguage: .german, targetLanguage: .english)
        try await Task.sleep(nanoseconds: 200_000_000)
        pane.copy(.alternative(0))
        XCTAssertEqual(clipboard.copied.last, "house")

        // Nothing to copy without a result.
        let emptyPane = makeTestAIPane(keychain: keychain, service: MockAIService(), clipboard: clipboard)
        emptyPane.copy(.casual)
        XCTAssertEqual(clipboard.copied.count, 3, "copying without a result must do nothing")
    }

    /// Issue #8: the default window width is ~700 pt with two panes and ~1050
    /// pt with the AI pane shown.
    func testAIPaneLayoutWidths() {
        XCTAssertEqual(AIPaneLayout.width(paneVisible: false), 700)
        XCTAssertEqual(AIPaneLayout.width(paneVisible: true), 1050)
    }

    /// Issue #8: the pane header shows provider + model; the privacy line is
    /// plain language and names the provider.
    @MainActor
    func testAIPaneHeaderAndPrivacyLine() {
        let settings = makeTestAISettings()
        settings.preset = .openRouter
        settings.model = "some-model"
        let pane = AIPaneViewModel(aiSettings: settings,
                                  preferences: makeTestPreferences(),
                                  clipboard: MockClipboardWriter(),
                                  service: MockAIService())
        XCTAssertEqual(pane.providerName, "OpenRouter")
        XCTAssertEqual(pane.headerLine, "OpenRouter · some-model")
        settings.model = ""
        XCTAssertEqual(pane.headerLine, "OpenRouter", "without a model the header shows only the provider")
        XCTAssertEqual(AIPaneViewModel.privacyLine(provider: pane.providerName), "Sent to OpenRouter — not offline.")
    }

    /// Issue #8: the settings-backed default service reads the provider
    /// settings at request time; without a key it answers "no API key" and
    /// never touches the network.
    @MainActor
    func testAIPaneDefaultServiceNeedsAKey() async {
        let keychain = MockAIKeychain() // no key
        let settings = makeTestAISettings(keychain: keychain)
        let service = SettingsBackedAITranslationService(settings: settings)
        let box = ResultBox()
        service.translate(text: "Haus", from: "German", to: "English") { box.result = $0 }
        try? await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(box.result, .failure(.noAPIKey))
    }

    /// Issue #8 source-level guard: the translator window really renders the
    /// third pane — gated on the configured key and toggle, with the AI
    /// toolbar toggle, header, loading indicator, error message, placeholder,
    /// selectable sections with copy buttons, the privacy line, and the
    /// window-width switch; the labels and privacy wording live in the pane
    /// view model file.
    func testAIPaneIsWiredInTheTranslatorView() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("if aiPane.isConfigured"), "the AI toggle must exist only when a key is stored")
        XCTAssertTrue(view.contains("aiPane.togglePane()"), "the AI show/hide toggle must be wired")
        XCTAssertTrue(view.contains("if aiPane.showsPane"), "the third pane must be gated on key + toggle")
        XCTAssertTrue(view.contains("AIPaneView(pane: aiPane"), "the third pane must be rendered")
        XCTAssertTrue(view.contains("pane.headerLine"), "the header must show provider + model")
        XCTAssertTrue(view.contains("pane.isLoading") && view.contains("ProgressView"), "a loading indicator must show while waiting")
        XCTAssertTrue(view.contains("pane.errorMessage"), "AI errors must show in the pane")
        XCTAssertTrue(view.contains("AI translation appears here"), "empty source must show the placeholder")
        XCTAssertTrue(view.contains("textSelection(.enabled)"), "the AI texts must be selectable")
        XCTAssertTrue(view.contains("pane.copy(section.copyTarget)"), "each section must have a copy button")
        XCTAssertTrue(view.contains("AIPaneViewModel.privacyLine(provider: pane.providerName)"), "the privacy line must sit under the pane")
        XCTAssertTrue(view.contains("AIPaneLayout.width(paneVisible:"), "toggling must resize the window between ~700 and ~1050 pt")
        XCTAssertTrue(view.contains("aiPane.update(sourceText:"), "the pane must follow the source text and languages")

        let paneModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AIPaneViewModel.swift"), encoding: .utf8)
        XCTAssertTrue(paneModel.contains("\"Casual\"") && paneModel.contains("\"Professional\""),
                      "sentence mode must have Casual and Professional sections")
        XCTAssertTrue(paneModel.contains("\"Sent to \\(provider) — not offline.\""),
                      "the privacy line must use the plain-language wording from the issue")

        let app = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/MacOSTranslatorApp.swift"), encoding: .utf8)
        XCTAssertTrue(app.contains("TranslatorWindowContent()"), "the window must size itself for two or three panes")
    }

    /// Issue #5 owner feedback (UI iteration): the translator window lays out
    /// each pane as a column with its own header row — source dropdown + Auto
    /// above the source box, target dropdown above the offline box, the AI
    /// toggle at the right edge of the target header — the swap arrows sit
    /// directly above the source/target divider, all header rows share one
    /// fixed height so the boxes align, header controls use fixed widths (they
    /// never resize with the window), the offline box carries its own
    /// description and an in-box Copy button while the bottom edge has no Copy
    /// button anymore, and the AI pane shows provider + model underneath the
    /// box next to the privacy line.
    func testTranslatorViewUsesAlignedPerPaneColumns() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("headerHeight"), "all pane header rows must share one fixed height so the text boxes align")
        XCTAssertTrue(view.contains("footerHeight"), "all pane footer/bottom lines must share one fixed height so the boxes end aligned")
        XCTAssertTrue(view.contains("Picker(\"Source language\""), "the source language dropdown must sit above the source box")
        XCTAssertTrue(view.contains("Picker(\"Target language\""), "the target language dropdown must sit above the offline target box")
        XCTAssertTrue(view.contains("pickerWidth: CGFloat = 250"), "the dropdowns must be wide enough to show the full language text, at a fixed width")
        XCTAssertTrue(view.contains("frame(width: Self.pickerWidth)"), "header controls must use fixed widths and never resize with the window")
        // Equal gaps between all panes, and no divider lines at all.
        XCTAssertEqual(view.components(separatedBy: "frame(width: Self.gapWidth)").count - 1, 2,
                       "exactly two fixed-width gaps (source|target and target|AI) must separate the panes equally")
        XCTAssertFalse(view.contains("Rectangle()"), "the thin divider lines between the panes must be removed")
        XCTAssertTrue(view.contains("ZStack(alignment: .top)"), "the swap button must sit centered above the gap between source and target pane")
        XCTAssertTrue(view.contains("arrow.left.arrow.right"), "the swap arrows must be the language toggle above the gap")
        // The offline box's description + Copy button sit in a line UNDER the box.
        let boxRange = view.range(of: "TextPane(text: .constant(output)")
        let labelRange = view.range(of: "Text(\"Mac OS Offline Translation\")")
        XCTAssertTrue(view.contains("Button(viewModel.copyConfirmation ? \"Copied\" : \"Copy\")"), "the offline box must have its own Copy button")
        XCTAssertNotNil(boxRange)
        XCTAssertNotNil(labelRange)
        if let boxRange, let labelRange {
            XCTAssertTrue(labelRange.lowerBound > boxRange.upperBound,
                          "\"Mac OS Offline Translation\" must sit at the bottom of the offline textbox, like the AI box's bottom line")
        }
        XCTAssertTrue(view.contains("Text(pane.headerLine)"), "the AI provider + model line must be shown (underneath the AI box)")
        // History sits between Clear and Translate in the source pane's footer.
        let clearRange = view.range(of: "Button(\"Clear\")")
        let historyRange = view.range(of: "Label(\"History\", systemImage:")
        let translateRange = view.range(of: "Button(\"Translate\")")
        XCTAssertNotNil(clearRange)
        XCTAssertNotNil(historyRange)
        XCTAssertNotNil(translateRange)
        if let clearRange, let historyRange, let translateRange {
            XCTAssertTrue(clearRange.lowerBound < historyRange.lowerBound && historyRange.lowerBound < translateRange.lowerBound,
                          "History must sit between Clear and Translate")
        }
    }

    /// Owner request (UI improvement): the empty offline translation box shows
    /// a dark grey "Offline translation appears here" placeholder inside the
    /// box, and the offline box looks like an AI section — the in-box title
    /// "offline translation" at the top-left inside the box (same position as
    /// "Casual" in the AI pane) with the Copy button at the top-right inside
    /// the box (the caption line under the box stays). The source box has its
    /// own in-box title "Source text" at the top-left inside it.
    func testBoxesHaveInBoxTitlesAndTopRightCopyButton() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("Text(infoText ?? \"Offline translation appears here\")"),
                      "the empty offline box must show the description placeholder (or the issue-#10 info text)")
        XCTAssertTrue(view.contains("if output.isEmpty"),
                      "the placeholder must show only while the offline box is empty")
        // In-box titles at the top-left inside the boxes: "Source text" before
        // the source TextPane, "offline translation" before the offline TextPane.
        let sourceBoxRange = view.range(of: "TextPane(text: $viewModel.sourceText")
        let sourceTitleRange = view.range(of: "Text(\"Source text\")")
        XCTAssertNotNil(sourceBoxRange)
        XCTAssertNotNil(sourceTitleRange)
        if let sourceBoxRange, let sourceTitleRange {
            XCTAssertTrue(sourceTitleRange.lowerBound < sourceBoxRange.lowerBound,
                          "\"Source text\" must sit inside the source box, above its text area")
        }
        let boxRange = view.range(of: "TextPane(text: .constant(output)")
        let titleRange = view.range(of: "Text(\"offline translation\")")
        let copyRange = view.range(of: "Button(viewModel.copyConfirmation ? \"Copied\" : \"Copy\")")
        let captionRange = view.range(of: "Text(\"Mac OS Offline Translation\")")
        XCTAssertNotNil(boxRange)
        XCTAssertNotNil(titleRange)
        XCTAssertNotNil(copyRange)
        XCTAssertNotNil(captionRange)
        if let boxRange, let titleRange, let copyRange, let captionRange {
            XCTAssertTrue(titleRange.lowerBound < boxRange.lowerBound,
                          "\"offline translation\" must sit inside the offline box at the top-left (like \"Casual\" in the AI box)")
            XCTAssertTrue(copyRange.lowerBound < boxRange.lowerBound && copyRange.lowerBound < captionRange.lowerBound,
                          "the Copy button must sit inside the offline box at the top-right, above the caption line under the box")
            XCTAssertTrue(titleRange.lowerBound < copyRange.lowerBound,
                          "the title must be left of the Copy button in the box's header row")
        }
        XCTAssertFalse(view.contains("ZStack(alignment: .bottomTrailing)"),
                       "the Copy button must not be a bottom-corner overlay anymore — it sits in the box's top header row")
        // All in-box title rows share one fixed height, and the AI box has an
        // (empty) title row above its placeholder, so "AI translation appears
        // here" starts at the same height as the other boxes' placeholder.
        XCTAssertTrue(view.contains("inBoxTitleHeight: CGFloat = 24"),
                      "all in-box title rows must share one fixed height so the placeholders align")
        let aiPaneSource = view.components(separatedBy: "struct AIPaneView").last ?? ""
        let emptyTitleRange = aiPaneSource.range(of: "HStack {}")
        let aiPlaceholderRange = aiPaneSource.range(of: "AI translation appears here")
        let loadingRange = aiPaneSource.range(of: "pane.isLoading")
        XCTAssertNotNil(emptyTitleRange)
        XCTAssertNotNil(aiPlaceholderRange)
        if let emptyTitleRange, let aiPlaceholderRange {
            XCTAssertTrue(emptyTitleRange.lowerBound < aiPlaceholderRange.lowerBound,
                          "the AI box must have an (empty) in-box title row above its placeholder, so the placeholder aligns with the other two boxes")
        }
        if let loadingRange, let emptyTitleRange {
            XCTAssertTrue(loadingRange.lowerBound < emptyTitleRange.lowerBound,
                          "real AI content (loading/error/sections) must start at the top of the box; the empty title row exists only above the placeholder, so the AI inline text aligns with the other boxes' inline text")
        }
        // The offline box's Copy button keeps a little space to the right inner
        // box frame (8 pt trailing padding), like the AI sections' copy buttons.
        let offlineTitleRow = view.components(separatedBy: "Text(\"offline translation\")").last?
            .components(separatedBy: "TextPane(text: .constant(output)").first ?? ""
        XCTAssertTrue(offlineTitleRow.contains(".padding(.trailing, 8)"),
                      "the offline box's title row must keep 8 pt space to the right inner box frame")
    }

    // MARK: - Issue #10: same source and target language (source-level guards)

    /// Issue #10 source-level guard: the fallback preference is fully removed —
    /// not in the Preferences model, not in the Preferences UI (no fallback
    /// picker, no filtered-out languages for the fixed source), and not in
    /// the translator view model (no silent target switch anymore).
    func testFallbackPreferenceIsRemovedSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let prefsFile = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/Preferences.swift"), encoding: .utf8)
        XCTAssertFalse(prefsFile.contains("fallbackLanguage"), "the fallback preference must be gone from the model")
        XCTAssertFalse(prefsFile.contains("fallbackLanguageCode"), "the stored fallback key must no longer be read")
        let prefsView = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertFalse(prefsView.contains("Fallback target language"), "the fallback picker must be gone from Preferences")
        XCTAssertFalse(prefsView.contains("filter { $0 != preferences.preferredTargetLanguage }"),
                       "the fixed-source picker must offer ALL languages (it may equal the target)")
        XCTAssertTrue(prefsView.contains("Picker(\"Fixed source language\", selection: $preferences.fixedSourceLanguage)"),
                      "the fixed-source picker must still exist")
        XCTAssertTrue(prefsView.contains(".help(\"May be the same"),
                      "the fixed-source picker must document that it may equal the target")
        let viewModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorViewModel.swift"), encoding: .utf8)
        XCTAssertFalse(viewModel.contains("fallbackTarget"), "the silent target switch must be gone from the view model")
        XCTAssertTrue(viewModel.contains("sameLanguageInfo"), "the same-language info state must exist in the view model")
        XCTAssertTrue(viewModel.contains("Source and target language are the same"),
                      "the info message must be the calm \"nothing to translate\" wording")
    }

    /// Issue #10 source-level guard: the offline pane really renders the
    /// same-language info state (grey, not error-styled) and the AI pane
    /// header shows the mode indicator; the prompt builder really has the
    /// same-language optimize branch.
    func testSameLanguageInfoStateAndOptimizeModeAreWiredSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertTrue(view.contains("viewModel.sameLanguageInfo"), "the offline box must read the info state")
        XCTAssertTrue(view.contains("Text(infoText ?? \"Offline translation appears here\")"),
                      "the offline box must show the info text in place of the placeholder (same grey styling, no red error)")
        XCTAssertTrue(view.contains("Text(aiPane.modeIndicator)"), "the AI pane header must show the mode indicator")
        let paneModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AIPaneViewModel.swift"), encoding: .utf8)
        XCTAssertTrue(paneModel.contains("· optimize"), "the mode indicator must mark the optimize mode")
        XCTAssertTrue(paneModel.contains("var isSameLanguage: Bool"), "the pane view model must detect same-language input")
        let service = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/AITranslationService.swift"), encoding: .utf8)
        XCTAssertTrue(service.contains("wordModeOptimizePrompt") && service.contains("sentenceModeOptimizePrompt"),
                      "the prompt builder must have the same-language optimize prompts")
        XCTAssertTrue(service.contains("if sourceLanguage == targetLanguage"),
                      "the prompt builder must branch on source == target")
    }

    // MARK: - Issue #13: focus the source box on window open and after controls

    /// Drains the main queue so a deferred (async-dispatched) focus request
    /// has run before the test asserts.
    @MainActor
    private func drainMainQueue() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }

    /// Issue #13: the exception rule — focus may move to the source box unless
    /// the current first responder is a read-only text view with a non-empty
    /// selection (the result pane with selected text).
    @MainActor
    func testMayFocusSourceExceptionRule() {
        XCTAssertTrue(SourceFocusRegistry.mayFocusSource(firstResponder: nil),
                      "no first responder → focus may move to the source box")
        XCTAssertTrue(SourceFocusRegistry.mayFocusSource(firstResponder: NSView()),
                      "a non-text first responder → focus may move")
        let editable = NSTextView()
        editable.isEditable = true
        editable.string = "source"
        editable.setSelectedRange(NSRange(location: 0, length: 3))
        XCTAssertTrue(SourceFocusRegistry.mayFocusSource(firstResponder: editable),
                      "the editable source box may (re)gain focus even with its own selection")
        let readOnlyEmpty = NSTextView()
        readOnlyEmpty.isEditable = false
        readOnlyEmpty.string = "result"
        XCTAssertTrue(SourceFocusRegistry.mayFocusSource(firstResponder: readOnlyEmpty),
                      "a read-only result pane WITHOUT a selection → focus may move")
        let readOnlySelected = NSTextView()
        readOnlySelected.isEditable = false
        readOnlySelected.string = "result"
        readOnlySelected.setSelectedRange(NSRange(location: 0, length: 6))
        XCTAssertFalse(SourceFocusRegistry.mayFocusSource(firstResponder: readOnlySelected),
                       "a read-only result pane WITH a non-empty selection → focus must STAY on the result")
    }

    /// Issue #13: a focus request moves the first responder to the registered
    /// source text view — unless the result pane currently holds a selection.
    @MainActor
    func testSourceFocusRegistryMovesFocusAndRespectsTheResultSelection() async {
        let registry = SourceFocusRegistry()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        let source = NSTextView()
        source.isEditable = true
        source.string = "source"
        let result = NSTextView()
        result.isEditable = false
        result.isSelectable = true
        result.string = "result text"
        window.contentView?.addSubview(source)
        window.contentView?.addSubview(result)
        registry.register(textView: source)

        // Result pane focused with a non-empty selection → the request is skipped.
        result.setSelectedRange(NSRange(location: 0, length: 6))
        window.makeFirstResponder(result)
        registry.requestFocus()
        await drainMainQueue()
        XCTAssertTrue(window.firstResponder === result,
                      "a selected result must keep focus (Cmd+C/Cmd+V keep acting on it)")

        // Result pane focused without a selection → focus moves to the source.
        result.setSelectedRange(NSRange(location: 0, length: 0))
        registry.requestFocus()
        await drainMainQueue()
        XCTAssertTrue(window.firstResponder === source,
                      "without a result selection, focus returns to the source box")
    }

    /// Issue #13: a focus request made before the window content exists stays
    /// pending and is performed when the source text view enters its window
    /// (the freshly-opened-window case: the menu-bar request fires before the
    /// window's content has been built).
    @MainActor
    func testSourceFocusRequestWaitsForTheWindowContent() async {
        let registry = SourceFocusRegistry()
        let source = NSTextView()
        source.isEditable = true
        source.string = "source"
        // Registered while not yet in a window (window still being built).
        registry.register(textView: source)
        registry.requestFocus()
        await drainMainQueue()
        // No window yet → nothing focused, the request stays pending, no crash.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView?.addSubview(source)
        // The text view entering its window re-registers (SourceFocusTextView
        // does this via viewDidMoveToWindow; simulated here directly).
        registry.register(textView: source)
        XCTAssertTrue(window.firstResponder === source,
                      "the pending request is performed as soon as the window exists")
    }

    /// Issue #13 source-level guard: the focus wiring really exists — the
    /// source box registers as the focus target, the window's controls and
    /// dropdowns request focus, the app delegate requests focus on open and on
    /// menu-bar raise, and the Preferences window stays untouched.
    func testSourceFocusIsWiredSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let focus = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/SourceFocus.swift"), encoding: .utf8)
        XCTAssertTrue(focus.contains("mayFocusSource") && focus.contains("selectedRange()") && focus.contains("isEditable"),
                      "the registry must implement the result-selection exception rule")
        XCTAssertTrue(focus.contains("makeFirstResponder"),
                      "the registry must move the first responder to the source box")
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertEqual(view.components(separatedBy: "isFocusTarget: true").count - 1, 1,
                       "exactly the source box must register as the focus target")
        XCTAssertTrue(view.contains("SourceFocusTextView"),
                      "the source box must use the window-attachment-reporting text view")
        XCTAssertEqual(view.components(separatedBy: "refocusSource()").count - 1, 12,
                       "Auto, Clear, Translate, swap, Copy, AI toggle, the preferred-language switch button (issue #14), History sheet dismiss, onAppear and both language dropdowns must request focus (11 call sites + the helper definition)")
        XCTAssertTrue(view.contains("private func refocusSource()") && view.contains("SourceFocusRegistry.shared.requestFocus()"),
                      "the view's focus helper must forward to the SourceFocusRegistry")
        let app = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/MacOSTranslatorApp.swift"), encoding: .utf8)
        XCTAssertEqual(app.components(separatedBy: "SourceFocusRegistry.shared.requestFocus()").count - 1, 2,
                       "the app delegate must request focus when the window is opened and when the menu bar icon raises it")
        let prefsView = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertFalse(prefsView.contains("SourceFocusRegistry"),
                       "the Preferences window must stay unchanged")
    }

    // MARK: - Issue #14: two preferred target languages + switch button

    /// Issue #14: the second preferred target language defaults to German,
    /// persists across reloads, and falls back to the default on unknown codes.
    @MainActor
    func testSecondPreferredTargetLanguageDefaultsAndPersistence() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(prefs.preferredTargetLanguage, .english)
        XCTAssertEqual(prefs.secondPreferredTargetLanguage, .german,
                       "Issue #14: the second preferred target language defaults to German")
        prefs.secondPreferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.secondPreferredTargetLanguage.code, "fr",
                       "The second preferred language must persist across reloads")
        XCTAssertEqual(reloaded.preferredTargetLanguage, .english,
                       "Changing the second must not touch the first")
        let defaults2 = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        defaults2.set("xx", forKey: Preferences.Keys.secondPreferredTargetLanguageCode)
        let prefs2 = Preferences(defaults: defaults2)
        XCTAssertEqual(prefs2.secondPreferredTargetLanguage, .german,
                       "An unknown stored language code must fall back to German")
    }

    /// Issue #14: the two preferred languages must never be equal — whichever
    /// one the user changes wins, the other moves to a different language
    /// automatically (same validation style as the old fallback rule); a
    /// stored equal pair is repaired on load.
    @MainActor
    func testPreferredTargetLanguagesMustDiffer() {
        // Changing the SECOND to equal the first moves the FIRST away.
        let prefs = makeTestPreferences() // English + German
        prefs.secondPreferredTargetLanguage = .english
        XCTAssertEqual(prefs.secondPreferredTargetLanguage, .english,
                       "The explicitly changed second language stays")
        XCTAssertNotEqual(prefs.preferredTargetLanguage, prefs.secondPreferredTargetLanguage,
                          "The two preferred languages must never be equal")
        // Changing the FIRST to equal the second moves the SECOND away.
        let prefs2 = makeTestPreferences() // English + German
        prefs2.preferredTargetLanguage = .german
        XCTAssertEqual(prefs2.preferredTargetLanguage, .german,
                       "The explicitly changed first language stays")
        XCTAssertNotEqual(prefs2.preferredTargetLanguage, prefs2.secondPreferredTargetLanguage,
                          "The two preferred languages must never be equal")
        // A stored equal pair is repaired on load.
        let defaults = UserDefaults(suiteName: "MacOSTranslatorTests-\(UUID().uuidString)")!
        defaults.set("en", forKey: Preferences.Keys.preferredTargetLanguageCode)
        defaults.set("en", forKey: Preferences.Keys.secondPreferredTargetLanguageCode)
        let prefs3 = Preferences(defaults: defaults)
        XCTAssertNotEqual(prefs3.preferredTargetLanguage, prefs3.secondPreferredTargetLanguage,
                          "A stored equal pair must be repaired on load")
    }

    /// Issue #14: "Reset to defaults" restores BOTH preferred languages
    /// (English + German) and the restoration persists across reloads.
    @MainActor
    func testResetToDefaultsRestoresBothPreferredLanguages() {
        let suite = "MacOSTranslatorTests-\(UUID().uuidString)"
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        prefs.preferredTargetLanguage = SupportedLanguage(code: "ja", name: "Japanese")
        prefs.secondPreferredTargetLanguage = SupportedLanguage(code: "fr", name: "French")
        prefs.resetToDefaults()
        XCTAssertEqual(prefs.preferredTargetLanguage, .english,
                       "Reset must restore English as the first preferred target")
        XCTAssertEqual(prefs.secondPreferredTargetLanguage, .german,
                       "Reset must restore German as the second preferred target")
        let reloaded = Preferences(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.preferredTargetLanguage, .english)
        XCTAssertEqual(reloaded.secondPreferredTargetLanguage, .german,
                       "The restored pair must persist across reloads")
    }

    /// Issue #14: the dropdown ordering — the two preferred languages pinned
    /// at the top (in order), then all remaining supported languages in their
    /// normal order; together the two groups cover every supported language.
    func testDropdownLanguagesPinThePreferredOnesFirst() {
        let english = SupportedLanguage.english
        let german = SupportedLanguage.german
        let french = SupportedLanguage(code: "fr", name: "French")
        let result = SupportedLanguage.dropdownLanguages(firstPreferred: english, secondPreferred: german)
        XCTAssertEqual(result.pinned, [english, german],
                       "The two preferred languages must be pinned at the top, in order")
        XCTAssertEqual(result.rest.count, SupportedLanguage.all.count - 2)
        XCTAssertFalse(result.rest.contains(english))
        XCTAssertFalse(result.rest.contains(german))
        XCTAssertEqual(result.rest.first, SupportedLanguage.all.first,
                       "The remaining languages keep their normal order")
        XCTAssertEqual(Set(result.pinned + result.rest), Set(SupportedLanguage.all),
                       "Pinned + rest together must cover every supported language exactly once")
        // Defensive: equal preferred languages are pinned only once.
        let deduped = SupportedLanguage.dropdownLanguages(firstPreferred: french, secondPreferred: french)
        XCTAssertEqual(deduped.pinned, [french])
        XCTAssertEqual(deduped.rest.count, SupportedLanguage.all.count - 1)
    }

    /// Issue #14: the pure switch rule — current = first → second, current =
    /// second → first, current = neither → first.
    func testToggledPreferredTargetRule() {
        let english = SupportedLanguage.english
        let german = SupportedLanguage.german
        let italian = SupportedLanguage(code: "it", name: "Italian")
        XCTAssertEqual(TranslatorViewModel.toggledPreferredTarget(current: english, first: english, second: german), german,
                       "Current = first preferred → switches to the second")
        XCTAssertEqual(TranslatorViewModel.toggledPreferredTarget(current: german, first: english, second: german), english,
                       "Current = second preferred → switches to the first")
        XCTAssertEqual(TranslatorViewModel.toggledPreferredTarget(current: italian, first: english, second: german), english,
                       "Current = neither preferred → jumps to the first")
    }

    /// Issue #14: the switch button re-translates the current source text
    /// immediately into the newly toggled target language (issue #11
    /// composition: the target-language didSet fires).
    @MainActor
    func testTogglePreferredTargetLanguageRetranslatesImmediately() async {
        let prefs = makeTestPreferences() // first English, second German
        let mock = MockTranslationService()
        mock.result = "Hallo Welt"
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        viewModel.sourceLanguage = SupportedLanguage(code: "es", name: "Spanish")
        viewModel.sourceText = "Hola"
        await viewModel.translateNow() // baseline: Spanish → English
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertEqual(mock.calls[0].target, .english)
        viewModel.togglePreferredTargetLanguage() // English (first) → German (second)
        XCTAssertEqual(viewModel.targetLanguage, .german)
        let deadline = Date().addingTimeInterval(2.0)
        while mock.calls.count < 2 && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(mock.calls.count, 2,
                       "The switch must re-translate the current source text immediately (issue #11)")
        XCTAssertEqual(mock.calls[1].target, .german,
                       "The re-translation must use the newly toggled target language")
    }

    /// Issue #14: with the target on neither preferred language, the switch
    /// jumps to the FIRST preferred language; with an empty source box it
    /// sends no request (issue #1 behavior kept).
    @MainActor
    func testTogglePreferredTargetLanguageJumpsToFirstWhenNeitherIsActive() async {
        let prefs = makeTestPreferences() // first English, second German
        let mock = MockTranslationService()
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        viewModel.targetLanguage = SupportedLanguage(code: "it", name: "Italian") // neither preferred
        viewModel.togglePreferredTargetLanguage()
        XCTAssertEqual(viewModel.targetLanguage, .english,
                       "Current = neither preferred → the switch jumps to the first preferred language")
        XCTAssertTrue(mock.calls.isEmpty,
                      "An empty source box must not trigger any translation (issue #1)")
        // Toggling again moves from the first to the second preferred language.
        viewModel.togglePreferredTargetLanguage()
        XCTAssertEqual(viewModel.targetLanguage, .german)
        XCTAssertTrue(mock.calls.isEmpty)
    }

    /// Issue #14 + #10: switching the target to the source language shows the
    /// calm grey "nothing to translate" info state instead of calling the
    /// engine — that IS the optimization mode (the AI pane optimizes when an
    /// API key is configured).
    @MainActor
    func testToggleToSameLanguageShowsInfoState() async {
        let prefs = makeTestPreferences() // first English, second German
        let mock = MockTranslationService()
        mock.result = "Hello world"
        let viewModel = TranslatorViewModel(service: mock, preferences: prefs, debouncer: Debouncer(delay: 60))
        viewModel.sourceLanguage = .german // fixed German source
        viewModel.sourceText = "Hallo Welt"
        await viewModel.translateNow() // baseline: German → English
        XCTAssertEqual(mock.calls.count, 1)
        XCTAssertFalse(viewModel.sameLanguageInfo)
        viewModel.togglePreferredTargetLanguage() // English → German == source
        let deadline = Date().addingTimeInterval(2.0)
        while !viewModel.sameLanguageInfo && Date() < deadline {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(viewModel.targetLanguage, .german)
        XCTAssertTrue(viewModel.sameLanguageInfo,
                      "Switching to source == target must show the issue-#10 info state (optimization mode)")
        XCTAssertEqual(mock.calls.count, 1,
                       "No engine call for same-language input (issue #10)")
        XCTAssertEqual(viewModel.translation, "")
    }

    /// Issue #14 source-level guard: the wiring really exists — the second
    /// preferred language in the Preferences model and UI, the pinned +
    /// divider dropdown content in BOTH window pickers, the switch button next
    /// to the target dropdown, and the toggle logic in the view model.
    func testIssue14IsWiredSourceGuard() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let prefsFile = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/Preferences.swift"), encoding: .utf8)
        XCTAssertTrue(prefsFile.contains("secondPreferredTargetLanguageCode"),
                      "the second preferred target language must be persisted")
        XCTAssertTrue(prefsFile.contains("var secondPreferredTargetLanguage: SupportedLanguage"),
                      "the Preferences model must offer the second preferred target language")
        let prefsView = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/PreferencesView.swift"), encoding: .utf8)
        XCTAssertTrue(prefsView.contains("Picker(\"Second preferred target language\", selection: $preferences.secondPreferredTargetLanguage)"),
                      "Preferences must offer the second preferred target language picker")
        let view = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorView.swift"), encoding: .utf8)
        XCTAssertEqual(view.components(separatedBy: "Divider()").count - 1, 2,
                       "both window dropdowns must draw a divider between the pinned preferred languages and the rest")
        XCTAssertEqual(view.components(separatedBy: "ForEach(dropdownLanguages.pinned)").count - 1, 2,
                       "both window dropdowns must pin the two preferred languages at the top")
        XCTAssertEqual(view.components(separatedBy: "ForEach(dropdownLanguages.rest)").count - 1, 2,
                       "both window dropdowns must list the remaining languages after the divider")
        XCTAssertTrue(view.contains("viewModel.togglePreferredTargetLanguage()"),
                      "the switch button must call the view model's toggle")
        XCTAssertTrue(view.contains("Switch the target language between the two preferred languages"),
                      "the switch button must carry a clear help text")
        let viewModel = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/TranslatorViewModel.swift"), encoding: .utf8)
        XCTAssertTrue(viewModel.contains("func togglePreferredTargetLanguage()"),
                      "the view model must implement the switch")
        XCTAssertTrue(viewModel.contains("toggledPreferredTarget"),
                      "the toggle rule must exist as a pure, testable function")
        let languageFile = try String(contentsOf: dir.appendingPathComponent("../MacOSTranslator/SupportedLanguage.swift"), encoding: .utf8)
        XCTAssertTrue(languageFile.contains("dropdownLanguages"),
                      "the dropdown ordering must be a pure helper on SupportedLanguage")
    }

}
