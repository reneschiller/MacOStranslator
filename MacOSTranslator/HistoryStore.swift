import Foundation
import SwiftData

/// A past translation kept in the in-app history (M7, SPEC.md section 2 item 9).
/// Plain value type so the view model and the tests never touch SwiftData
/// directly; the real store maps it to the `@Model` below.
struct HistoryEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    var sourceText: String
    var translation: String
    /// nil means the source language was auto-detected.
    var sourceLanguageCode: String?
    var targetLanguageCode: String
    var timestamp: Date = Date()
}

/// SwiftData model for one history row. Stored on disk by the app, in-app
/// only — nothing is synced anywhere (SPEC.md: "no cloud").
@Model
final class TranslationHistoryItem {
    var id: UUID
    var sourceText: String
    var translation: String
    var sourceLanguageCode: String?
    var targetLanguageCode: String
    var timestamp: Date

    init(id: UUID = UUID(), sourceText: String, translation: String,
         sourceLanguageCode: String?, targetLanguageCode: String, timestamp: Date = Date()) {
        self.id = id
        self.sourceText = sourceText
        self.translation = translation
        self.sourceLanguageCode = sourceLanguageCode
        self.targetLanguageCode = targetLanguageCode
        self.timestamp = timestamp
    }
}

/// The history behind the translator window (M7). The app uses
/// `SwiftDataHistoryStore`; the unit tests use an in-memory mock, so no test
/// ever touches the real database. Main-actor isolated like the rest of the
/// app's UI-side code.
@MainActor
protocol HistoryStoring: AnyObject {
    /// Adds an entry and trims the history to the most recent `Self.maxEntries`.
    func add(_ entry: HistoryEntry)
    /// The most recent entries first, at most `limit` of them.
    func recent(limit: Int) -> [HistoryEntry]
    /// Deletes all entries.
    func clear()
}

/// The real, on-disk history (SwiftData). All access happens on the main actor,
/// like the rest of the app's UI-side code.
@MainActor
final class SwiftDataHistoryStore: HistoryStoring {
    /// SPEC.md: history keeps the last 20 translations.
    static let maxEntries = 20

    /// The container must be kept alive for as long as the context is used —
    /// releasing it makes later inserts crash inside SwiftData.
    private let container: ModelContainer
    private let context: ModelContext

    init(container: ModelContainer) {
        self.container = container
        self.context = container.mainContext
    }

    func add(_ entry: HistoryEntry) {
        context.insert(TranslationHistoryItem(
            id: entry.id,
            sourceText: entry.sourceText,
            translation: entry.translation,
            sourceLanguageCode: entry.sourceLanguageCode,
            targetLanguageCode: entry.targetLanguageCode,
            timestamp: entry.timestamp
        ))
        trimToMaxEntries()
        try? context.save()
    }

    func recent(limit: Int) -> [HistoryEntry] {
        var descriptor = FetchDescriptor<TranslationHistoryItem>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = max(0, limit)
        guard let items = try? context.fetch(descriptor) else { return [] }
        return items.map {
            HistoryEntry(id: $0.id, sourceText: $0.sourceText, translation: $0.translation,
                         sourceLanguageCode: $0.sourceLanguageCode,
                         targetLanguageCode: $0.targetLanguageCode, timestamp: $0.timestamp)
        }
    }

    func clear() {
        guard let items = try? context.fetch(FetchDescriptor<TranslationHistoryItem>()) else { return }
        for item in items { context.delete(item) }
        try? context.save()
    }

    /// Keeps only the newest `maxEntries` rows.
    private func trimToMaxEntries() {
        var descriptor = FetchDescriptor<TranslationHistoryItem>(
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        descriptor.fetchLimit = Self.maxEntries + 1
        guard let items = try? context.fetch(descriptor), items.count > Self.maxEntries else { return }
        for item in items.dropFirst(Self.maxEntries) {
            context.delete(item)
        }
    }
}

/// A history store that keeps nothing. Used as the default in tests and as a
/// safe fallback so the real on-disk database is only created by the app.
@MainActor
final class NullHistoryStore: HistoryStoring {
    func add(_ entry: HistoryEntry) {}
    func recent(limit: Int) -> [HistoryEntry] { [] }
    func clear() {}
}

/// The app-wide history database (M7): a SwiftData container stored on disk
/// (in the app's Application Support folder), never in the cloud. Created
/// lazily on first use; if the on-disk store cannot be opened the app falls
/// back to an in-memory store rather than crashing.
@MainActor
enum SharedHistoryStore {
    static let shared: HistoryStoring = {
        let schema = Schema([TranslationHistoryItem.self])
        do {
            return SwiftDataHistoryStore(container: try ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)]
            ))
        } catch {
            return SwiftDataHistoryStore(container: try! ModelContainer(
                for: schema,
                configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]
            ))
        }
    }()
}
