import Foundation
import Combine
import Security

/// Issue #6 (sub-issue of #5): the optional AI provider settings shown in
/// Preferences → "AI translation". This file is deliberately free of UI and
/// Sparkle, and is compiled into both the app and the test target; the
/// system-dependent parts (macOS Keychain, network) sit behind small
/// protocols, so tests use mocks and no real Keychain or network access runs
/// inside the test suite.
///
/// The API key is stored in the macOS Keychain ONLY — never in UserDefaults,
/// never logged, never committed. The feature counts as "configured" only when
/// a key exists in the Keychain; without a key no AI UI exists anywhere in the
/// app (the third pane of the parent issue #5 appears only then).

/// The selectable AI provider presets. All presets speak the OpenAI-compatible
/// Chat Completions API, so the app needs only one code path; `custom` lets
/// the user enter any OpenAI-compatible base URL.
enum AIProviderPreset: String, CaseIterable, Identifiable, Sendable {
    case mistral
    case openai
    case openRouter = "openRouter"
    case custom

    /// The default provider preset.
    static let defaultPreset: AIProviderPreset = .mistral

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .mistral: return "Mistral"
        case .openai: return "OpenAI"
        case .openRouter: return "OpenRouter"
        case .custom: return "Custom"
        }
    }

    /// The preset's OpenAI-compatible base URL, or nil for `custom` (the user
    /// then enters their own URL).
    var baseURL: String? {
        switch self {
        case .mistral: return "https://api.mistral.ai/v1"
        case .openai: return "https://api.openai.com/v1"
        case .openRouter: return "https://openrouter.ai/api/v1"
        case .custom: return nil
        }
    }
}

/// Where the AI provider API key lives: the macOS Keychain only. Behind a
/// protocol so the unit tests use an in-memory mock and never touch the
/// real Keychain.
protocol AIKeychainStoring {
    /// The stored key, or nil when none is stored.
    func storedAPIKey() -> String?
    /// Stores (or replaces) the key. Throws on Keychain errors.
    func saveAPIKey(_ key: String) throws
    /// Deletes the stored key. Succeeds silently when no key is stored.
    func deleteAPIKey() throws
}

/// The real Keychain-backed store: one generic-password item for the app.
final class KeychainAIKeyStore: AIKeychainStoring {
    private let service = "com.reneschiller.MacOSTranslator"
    private let account = "aiProviderAPIKey"

    private func query() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func storedAPIKey() -> String? {
        var item = query()
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveAPIKey(_ key: String) throws {
        let data = Data(key.utf8)
        let attributes = query().merging([kSecValueData as String: data]) { _, new in new }
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update = [kSecValueData as String: data]
            let updateStatus = SecItemUpdate(query() as CFDictionary, update as CFDictionary)
            guard updateStatus == errSecSuccess else {
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(updateStatus))
            }
        } else if status != errSecSuccess {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    func deleteAPIKey() throws {
        let status = SecItemDelete(query() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

/// Parses the OpenAI-compatible `GET <base URL>/models` response
/// (`{"object": "list", "data": [{"id": "…", …}, …]}`) into the sorted model
/// IDs. Pure Foundation, fully unit-testable.
enum AIModelListParser {
    enum ParseError: Error { case malformedResponse }

    static func parseModelIDs(from data: Data) throws -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = json["data"] as? [[String: Any]] else {
            throw ParseError.malformedResponse
        }
        return entries.compactMap { $0["id"] as? String }.sorted()
    }
}

/// Fetches the provider's model list. The real implementation performs the
/// OpenAI-compatible `GET <base URL>/models` with the API key as bearer
/// token; tests use a mock, so no network runs inside the test suite.
protocol AIModelListFetching {
    func fetchModels(baseURL: URL, apiKey: String, completion: @escaping (Result<[String], Error>) -> Void)
}

/// The real fetcher: GET <base URL>/models, Authorization: Bearer <key>.
final class URLSessionModelListFetcher: AIModelListFetching {
    func fetchModels(baseURL: URL, apiKey: String, completion: @escaping (Result<[String], Error>) -> Void) {
        var request = URLRequest(url: baseURL.appendingPathComponent("models"))
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let data else {
                completion(.failure(AIModelListParser.ParseError.malformedResponse))
                return
            }
            do {
                completion(.success(try AIModelListParser.parseModelIDs(from: data)))
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }
}

/// Issue #6: the observable model behind the Preferences "AI translation"
/// section. Provider preset, base URL, and model are persisted in UserDefaults
/// (plain, non-secret values); the API key itself lives only in the Keychain
/// (see `AIKeychainStoring`). Main-actor isolated like the rest of the app's
/// UI-facing objects; tests create instances with an isolated UserDefaults
/// suite and mock keychain/fetcher.
@MainActor
final class AIProviderSettings: ObservableObject {
    /// The app-wide instance, backed by UserDefaults.standard and the real
    /// Keychain.
    static let shared = AIProviderSettings()

    /// Plain-language privacy note shown in the AI translation section.
    static let privacyNote = "When the AI pane is visible, the text you type is sent to the selected provider. The built-in Apple translation always stays fully offline on your Mac."

    /// UserDefaults keys for the non-secret settings. The API key is never
    /// written here.
    enum Keys {
        static let providerPreset = "aiProviderPreset"
        static let baseURL = "aiProviderBaseURL"
        static let model = "aiProviderModel"
    }

    private let defaults: UserDefaults
    private let keychain: AIKeychainStoring
    private let fetcher: AIModelListFetching

    /// The selected provider preset (default: Mistral). Picking a preset
    /// prefills the base URL.
    @Published var preset: AIProviderPreset {
        didSet {
            defaults.set(preset.rawValue, forKey: Keys.providerPreset)
            if let url = preset.baseURL {
                baseURLString = url
            }
        }
    }

    /// The base URL. Prefilled by the preset; editable only for `custom`.
    @Published var baseURLString: String {
        didSet { defaults.set(baseURLString, forKey: Keys.baseURL) }
    }

    /// The selected model (persisted; picked from the provider's model list
    /// when that could be loaded, free text otherwise).
    @Published var model: String {
        didSet { defaults.set(model, forKey: Keys.model) }
    }

    /// True when an API key exists in the Keychain.
    @Published private(set) var hasStoredAPIKey = false

    /// The provider's models, once the list could be loaded.
    @Published private(set) var availableModels: [String] = []
    /// The error shown when the model list could not be loaded (the model
    /// field then falls back to free text).
    @Published private(set) var modelsFetchError: String?
    @Published private(set) var isFetchingModels = false

    init(defaults: UserDefaults = .standard,
         keychain: AIKeychainStoring = KeychainAIKeyStore(),
         fetcher: AIModelListFetching = URLSessionModelListFetcher()) {
        self.defaults = defaults
        self.keychain = keychain
        self.fetcher = fetcher
        // baseURLString is assigned first because the preset's didSet prefills it.
        self.baseURLString = defaults.string(forKey: Keys.baseURL) ?? AIProviderPreset.defaultPreset.baseURL ?? ""
        self.preset = defaults.string(forKey: Keys.providerPreset).flatMap { AIProviderPreset(rawValue: $0) } ?? .defaultPreset
        // Restore the stored base URL when one exists (the preset didSet may
        // have prefilled the field with the preset's URL).
        if let stored = defaults.string(forKey: Keys.baseURL) {
            self.baseURLString = stored
        }
        self.model = defaults.string(forKey: Keys.model) ?? ""
        self.hasStoredAPIKey = keychain.storedAPIKey() != nil
    }

    /// The feature counts as "configured" only when a key exists in the
    /// Keychain; without a key the AI pane must not exist anywhere in the app.
    var isConfigured: Bool { hasStoredAPIKey }

    /// The effective base URL, or nil when the field is empty/invalid.
    var effectiveBaseURL: URL? {
        let trimmed = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed)
    }

    /// Re-reads whether a key is stored (e.g. when the Preferences window opens).
    func refreshHasStoredAPIKey() {
        hasStoredAPIKey = keychain.storedAPIKey() != nil
    }

    /// Stores the key in the Keychain (only), then loads the model list.
    /// Returns false (and stores nothing) when the key is empty or the
    /// Keychain write fails.
    @discardableResult
    func saveAPIKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        do {
            try keychain.saveAPIKey(trimmed)
        } catch {
            return false
        }
        hasStoredAPIKey = true
        refreshModels()
        return true
    }

    /// Deletes the key from the Keychain ("Remove key" button).
    func removeAPIKey() {
        try? keychain.deleteAPIKey()
        hasStoredAPIKey = false
        availableModels = []
        modelsFetchError = nil
    }

    /// Fetches the provider's model list (GET <base URL>/models). On success
    /// the models are shown in a dropdown and the current selection is kept
    /// when possible; on failure a clear error is shown and the model field
    /// falls back to free text.
    func refreshModels() {
        guard hasStoredAPIKey,
              let key = keychain.storedAPIKey(),
              let base = effectiveBaseURL else { return }
        isFetchingModels = true
        modelsFetchError = nil
        fetcher.fetchModels(baseURL: base, apiKey: key) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.isFetchingModels = false
                switch result {
                case .success(let models):
                    self.availableModels = models
                    self.modelsFetchError = nil
                    if !models.contains(self.model), let first = models.first {
                        self.model = first
                    }
                case .failure(let error):
                    self.availableModels = []
                    self.modelsFetchError = "Could not load the model list from the provider (\(error.localizedDescription)). Check the base URL and API key, or enter the model name manually below."
                }
            }
        }
    }

    /// Resets provider, base URL, and model to the defaults. Does NOT delete
    /// the stored API key (issue #6: "Reset to defaults" must not touch the
    /// Keychain).
    func resetToDefaults() {
        preset = .defaultPreset
        baseURLString = AIProviderPreset.defaultPreset.baseURL ?? ""
        model = ""
        availableModels = []
        modelsFetchError = nil
    }
}
