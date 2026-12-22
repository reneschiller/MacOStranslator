import Foundation

/// Issue #7 (sub-issue of parent #5): the AI service layer that talks to the
/// configured AI provider (settings and Keychain storage are owned by
/// sub-issue #6, see `AIProviderSettings.swift`). This file is deliberately
/// free of UI and Sparkle and is compiled into both the app and the test
/// target; the system-dependent parts (macOS Keychain, network) sit behind
/// small protocols, so tests use mocks and no real Keychain or network access
/// runs inside the test suite.
///
/// The API key is read ONLY from the macOS Keychain (`AIKeychainStoring`) —
/// never from UserDefaults, never hardcoded, and never logged (neither the key
/// nor the Authorization header). The built-in Apple translation
/// (`TranslationService`) is a completely separate code path and is unaffected
/// by any AI error.

// MARK: - Mode rule

/// The two prompt modes: a source text of 1-2 words asks for alternative
/// translations, anything longer asks for a casual/professional pair.
enum AITranslationMode: Equatable, Sendable {
    case word
    case sentence

    /// The mode rule: the trimmed source text has 1-2 whitespace-separated
    /// words -> word mode; otherwise sentence mode.
    static func mode(for text: String) -> AITranslationMode {
        let wordCount = text.split { $0.isWhitespace }.count
        return (1...2).contains(wordCount) ? .word : .sentence
    }
}

// MARK: - Result & errors

/// One alternative translation in word mode, with a short usage note
/// (register, context, or nuance).
struct AIWordAlternative: Equatable, Sendable {
    let translation: String
    let usage: String
}

/// What the AI pane shows after a successful request.
enum AITranslationResult: Equatable, Sendable {
    case wordAlternatives([AIWordAlternative])
    case sentence(casual: String, professional: String)
}

/// Errors the AI service can produce, each mapped to a plain-language message.
enum AITranslationError: Error, Equatable, Sendable {
    case noAPIKey
    case invalidAPIKey
    case noConnection
    case rateLimitReached
    case unparseableResponse
    case requestFailed
}

extension AITranslationError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No API key is stored. Add one in Preferences → AI translation."
        case .invalidAPIKey:
            return "The AI provider rejected the API key. Check the key in Preferences → AI translation."
        case .noConnection:
            return "No internet connection. The AI translation needs a connection; the built-in Apple translation still works fully offline."
        case .rateLimitReached:
            return "The AI provider's rate limit or quota is reached. Please try again later."
        case .unparseableResponse:
            return "The AI provider returned an answer that could not be understood. Please try again."
        case .requestFailed:
            return "AI translation failed. Please try again."
        }
    }
}

// MARK: - Prompts (pure)

/// Builds the two prompts. Both prompts contain the source language (the
/// detected one, or "auto"), the target language, and the source text, and
/// instruct the model to answer with JSON only. Issue #10: when source and
/// target language are the SAME, the prompts switch to an "optimize" branch —
/// the model improves the text in that language (grammar, spelling, style,
/// clarity, natural phrasing) instead of translating it. The JSON shapes stay
/// exactly the same, so response parsing is unchanged.
enum AIPromptBuilder {
    /// Word mode: asks for a JSON array of alternatives,
    /// [{"translation": "...", "usage": "..."}], each with a short usage note
    /// (register, context, nuance). No casual/professional split in word mode.
    /// Same source and target language -> optimize branch (wording options /
    /// synonyms in the same language).
    static func wordModePrompt(sourceLanguage: String, targetLanguage: String, text: String) -> String {
        if sourceLanguage == targetLanguage {
            return wordModeOptimizePrompt(language: sourceLanguage, text: text)
        }
        return """
        You are a professional translator. Translate the word or short phrase below from \(sourceLanguage) into \(targetLanguage).

        Respond with JSON only — no explanations, no markdown, no code fences — in exactly this shape, an array of alternative translations:
        [{"translation": "...", "usage": "..."}, ...]
        Each "usage" is a short note about register, context, or nuance (for example "formal", "informal", "used in Austria").

        Source language: \(sourceLanguage)
        Target language: \(targetLanguage)
        Text to translate: \(text)
        """
    }

    /// Sentence mode: asks for JSON {"casual": "...", "professional": "..."}.
    /// Same source and target language -> optimize branch (polished casual and
    /// professional versions of the same-language text).
    static func sentenceModePrompt(sourceLanguage: String, targetLanguage: String, text: String) -> String {
        if sourceLanguage == targetLanguage {
            return sentenceModeOptimizePrompt(language: sourceLanguage, text: text)
        }
        return """
        You are a professional translator. Translate the text below from \(sourceLanguage) into \(targetLanguage).

        Respond with JSON only — no explanations, no markdown, no code fences — in exactly this shape:
        {"casual": "...", "professional": "..."}
        "casual" is the everyday, conversational translation; "professional" is the formal, written one.

        Source language: \(sourceLanguage)
        Target language: \(targetLanguage)
        Text to translate: \(text)
        """
    }

    /// Issue #10, word mode with source == target: asks for alternative
    /// wordings / synonyms IN THE SAME LANGUAGE (not a translation). The JSON
    /// shape is unchanged — [{"translation": "...", "usage": "..."}], where
    /// "translation" now carries the alternative wording and "usage" its nuance.
    static func wordModeOptimizePrompt(language: String, text: String) -> String {
        """
        You are a professional editor. The word or short phrase below is already in \(language) — do NOT translate it. Instead, suggest alternative wordings (synonyms) in \(language) that fit different registers, contexts, or nuances.

        Respond with JSON only — no explanations, no markdown, no code fences — in exactly this shape, an array of alternatives:
        [{"translation": "...", "usage": "..."}, ...]
        Each "translation" is an alternative wording in \(language); each "usage" is a short note about register, context, or nuance (for example "formal", "informal", "more concise").

        Language: \(language)
        Text to improve: \(text)
        """
    }

    /// Issue #10, sentence mode with source == target: asks for polished
    /// versions of the same-language text (not a translation). The JSON shape
    /// is unchanged — {"casual": "...", "professional": "..."}.
    static func sentenceModeOptimizePrompt(language: String, text: String) -> String {
        """
        You are a professional editor. Improve the text below in \(language) — correct its grammar, spelling, punctuation, and style, and make it clearer and more natural — without changing its meaning. Do NOT translate it; the improved text stays in \(language).

        Respond with JSON only — no explanations, no markdown, no code fences — in exactly this shape:
        {"casual": "...", "professional": "..."}
        "casual" is the polished everyday, conversational version; "professional" is the polished formal, written version. Both are in \(language).

        Language: \(language)
        Text to improve: \(text)
        """
    }
}

// MARK: - Response parsing (pure, defensive)

/// Parses an OpenAI-compatible chat-completions response into the result shape
/// the current mode asked for. Defensive: trims whitespace, strips markdown
/// code fences if the model added them anyway, tolerates missing fields, and
/// never crashes on an unparseable answer.
enum AITranslationParser {
    static func parseResponse(data: Data, mode: AITranslationMode) throws -> AITranslationResult {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AITranslationError.unparseableResponse
        }
        return try parseContent(content, mode: mode)
    }

    static func parseContent(_ content: String, mode: AITranslationMode) throws -> AITranslationResult {
        var text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip a markdown code fence if the model wrapped the JSON anyway.
        if text.hasPrefix("```") {
            text = String(text.dropFirst(3))
            if text.lowercased().hasPrefix("json") { text = String(text.dropFirst(4)) }
            if let fence = text.range(of: "```", options: .backwards) {
                text = String(text[..<fence.lowerBound])
            }
            text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let data = Data(text.utf8)
        switch mode {
        case .word:
            // Issue #12: tolerant word-mode parsing — models often wrap the
            // alternatives array in an object or use different key names, so
            // accept a bare array OR an object containing the array under a
            // common key, and read the wording/usage under several key names.
            // Invalid entries are skipped; only an answer with no usable
            // alternative at all is unparseable.
            guard let alternatives = wordAlternatives(inJSONText: text), !alternatives.isEmpty else {
                throw AITranslationError.unparseableResponse
            }
            return .wordAlternatives(alternatives)
        case .sentence:
            // The JSON contract stays {"casual", "professional"}; issue #12
            // only adds light tolerance for the key spelling/case.
            guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let casual = stringValue(of: object, forKeys: ["casual"]),
                  let professional = stringValue(of: object, forKeys: ["professional"]) else {
                throw AITranslationError.unparseableResponse
            }
            return .sentence(casual: casual, professional: professional)
        }
    }

    // MARK: Issue #12: tolerant word-mode extraction (pure)

    /// Keys under which models commonly wrap the alternatives array when they
    /// answer with an object instead of a bare top-level array.
    private static let wordArrayContainerKeys = ["alternatives", "translations", "options", "words", "results", "items", "entries", "data"]
    /// Keys an entry may carry the wording under, and the usage note under.
    private static let wordTranslationKeys = ["translation", "word", "text", "alternative"]
    private static let wordUsageKeys = ["usage", "note", "context", "nuance"]

    /// Extracts the word alternatives from a model answer's JSON text. Accepts
    /// a top-level array of entries, an object wrapping such an array under a
    /// common key, or an object that is itself a single entry. Returns nil when
    /// nothing usable is found.
    private static func wordAlternatives(inJSONText text: String) -> [AIWordAlternative]? {
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { return nil }
        let entries: [[String: Any]]
        if let array = json as? [Any] {
            entries = array.compactMap { $0 as? [String: Any] }
        } else if let object = json as? [String: Any] {
            let lowercased = lowercasedKeys(of: object)
            if let wrapped = wordArrayContainerKeys.compactMap({ (lowercased[$0] as? [Any])?.compactMap({ $0 as? [String: Any] }) }).first {
                entries = wrapped
            } else if let single = alternative(fromLowercasedObject: lowercased) {
                // A single alternative wrapped in an object: {"translation": "...", ...}
                return [single]
            } else {
                return nil
            }
        } else {
            return nil
        }
        return entries.compactMap { alternative(fromLowercasedObject: lowercasedKeys(of: $0)) }
    }

    /// Returns the object with all keys lowercased (tolerant key matching).
    private static func lowercasedKeys(of object: [String: Any]) -> [String: Any] {
        object.reduce(into: [String: Any]()) { $0[$1.key.lowercased()] = $1.value }
    }

    /// Reads one entry (a [String: Any] with lowercased keys) into an
    /// alternative: the wording under "translation"/"word"/"text"/"alternative",
    /// the usage note under "usage"/"note"/"context"/"nuance". Nil when the
    /// entry has no non-empty wording.
    private static func alternative(fromLowercasedObject object: [String: Any]) -> AIWordAlternative? {
        guard let translation = wordTranslationKeys.compactMap({ object[$0] as? String })
            .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        let usage = wordUsageKeys.compactMap({ object[$0] as? String }).first ?? ""
        return AIWordAlternative(translation: translation, usage: usage)
    }

    /// Case-insensitive string lookup in an object.
    private static func stringValue(of object: [String: Any], forKeys keys: [String]) -> String? {
        let lowercased = lowercasedKeys(of: object)
        return keys.compactMap { lowercased[$0] as? String }.first
    }
}

// MARK: - Error mapping (pure)

/// Maps a raw transport outcome to the plain-language error states:
/// 401/403 -> invalid API key; no connection -> no internet connection;
/// 429 -> rate limit / quota reached; anything else -> generic failure.
enum AIResponseHandler {
    static func handle(data: Data?, response: URLResponse?, error: Error?, mode: AITranslationMode) -> Result<AITranslationResult, AITranslationError> {
        if let error {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return .failure(.requestFailed)
            }
            // Any other transport-level error means the request never reached
            // the provider: no internet, DNS failure, timeout, …
            if error is URLError {
                return .failure(.noConnection)
            }
            return .failure(.requestFailed)
        }
        if let http = response as? HTTPURLResponse {
            switch http.statusCode {
            case 401, 403:
                return .failure(.invalidAPIKey)
            case 429:
                return .failure(.rateLimitReached)
            case 200..<300:
                break
            default:
                return .failure(.requestFailed)
            }
        }
        guard let data else { return .failure(.requestFailed) }
        do {
            return .success(try AITranslationParser.parseResponse(data: data, mode: mode))
        } catch let aiError as AITranslationError {
            return .failure(aiError)
        } catch {
            return .failure(.unparseableResponse)
        }
    }
}

// MARK: - Transport (network behind a protocol, so tests use a mock)

/// A cancellable in-flight request.
protocol AITransportTask: Sendable {
    func cancel()
}

/// The network layer behind the AI service. The real implementation uses
/// URLSession; tests use a mock, so no network runs inside the test suite.
protocol AITransport: Sendable {
    func dataTask(with request: URLRequest,
                  completion: @escaping @Sendable (Data?, URLResponse?, Error?) -> Void) -> AITransportTask
}

/// The real transport: URLSession's data task.
final class URLSessionTransport: AITransport {
    private struct TaskBox: AITransportTask, @unchecked Sendable {
        let task: URLSessionDataTask
        func cancel() { task.cancel() }
    }

    func dataTask(with request: URLRequest,
                  completion: @escaping @Sendable (Data?, URLResponse?, Error?) -> Void) -> AITransportTask {
        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            completion(data, response, error)
        }
        task.resume()
        return TaskBox(task: task)
    }
}

// MARK: - The service

/// The AI translation service. The app uses `URLSessionAITranslationService`
/// wrapped in `DebouncedAITranslationService`; tests use mocks (same pattern as
/// `TranslationService`).
protocol AITranslationServing: Sendable {
    /// Requests an AI translation of `text` from `sourceLanguage` (nil or
    /// "auto" = auto-detect) into `targetLanguage`. The completion is always
    /// called on the main queue.
    func translate(text: String,
                   from sourceLanguage: String?,
                   to targetLanguage: String,
                   completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void)
    /// Cancels any in-flight request.
    func cancelInFlight()
}

/// The real implementation: one OpenAI-compatible chat-completions POST to
/// `<base URL>/chat/completions`, authorized with the Keychain-stored key.
final class URLSessionAITranslationService: AITranslationServing, @unchecked Sendable {
    private let baseURL: URL
    private let model: String
    private let keyStore: AIKeychainStoring
    private let transport: AITransport
    private let lock = NSLock()
    private var currentTask: AITransportTask?

    init(baseURL: URL,
         model: String,
         keyStore: AIKeychainStoring = KeychainAIKeyStore(),
         transport: AITransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.model = model
        self.keyStore = keyStore
        self.transport = transport
    }

    func translate(text: String,
                   from sourceLanguage: String?,
                   to targetLanguage: String,
                   completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void) {
        // The API key is read ONLY from the Keychain here — never from
        // UserDefaults, never hardcoded. Without a key no request is made at all.
        guard let apiKey = keyStore.storedAPIKey(), !apiKey.isEmpty else {
            DispatchQueue.main.async { completion(.failure(.noAPIKey)) }
            return
        }
        let mode = AITranslationMode.mode(for: text)
        let source = sourceLanguage ?? "auto"
        let prompt: String
        switch mode {
        case .word:
            prompt = AIPromptBuilder.wordModePrompt(sourceLanguage: source, targetLanguage: targetLanguage, text: text)
        case .sentence:
            prompt = AIPromptBuilder.sentenceModePrompt(sourceLanguage: source, targetLanguage: targetLanguage, text: text)
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("chat/completions"))
        request.httpMethod = "POST"
        // The Authorization header carries the key; it is never logged.
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        guard let body = try? JSONSerialization.data(withJSONObject: [
            "model": model,
            "messages": [
                ["role": "system", "content": prompt],
                ["role": "user", "content": text],
            ],
            "temperature": 0.3,
            // Issue #12: ask the provider for strict JSON (OpenAI-compatible;
            // Mistral, OpenAI and OpenRouter support it). The parser still
            // tolerates whatever shape the model actually returns.
            "response_format": ["type": "json_object"],
        ]) else {
            DispatchQueue.main.async { completion(.failure(.requestFailed)) }
            return
        }
        request.httpBody = body
        cancelInFlight()
        let task = transport.dataTask(with: request) { data, response, error in
            let result = AIResponseHandler.handle(data: data, response: response, error: error, mode: mode)
            DispatchQueue.main.async { completion(result) }
        }
        lock.lock()
        currentTask = task
        lock.unlock()
    }

    func cancelInFlight() {
        lock.lock()
        let task = currentTask
        currentTask = nil
        lock.unlock()
        task?.cancel()
    }
}

/// Debounced wrapper: waits ~1 s after typing stops before sending the
/// request, and cancels any in-flight request when the text changes.
final class DebouncedAITranslationService: AITranslationServing, @unchecked Sendable {
    private let service: any AITranslationServing
    private let debouncer: Debouncer

    init(service: any AITranslationServing, delay: TimeInterval = 1.0) {
        self.service = service
        self.debouncer = Debouncer(delay: delay)
    }

    func translate(text: String,
                   from sourceLanguage: String?,
                   to targetLanguage: String,
                   completion: @escaping @Sendable (Result<AITranslationResult, AITranslationError>) -> Void) {
        // The text changed: cancel any in-flight request, then debounce the new one.
        service.cancelInFlight()
        debouncer.schedule { [weak self] in
            self?.service.translate(text: text, from: sourceLanguage, to: targetLanguage, completion: completion)
        }
    }

    func cancelInFlight() {
        debouncer.cancel()
        service.cancelInFlight()
    }
}
