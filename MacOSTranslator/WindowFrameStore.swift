import Foundation
import CoreGraphics

/// Codable snapshot of a window frame.
private struct StoredWindowFrame: Codable, Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
}

/// Remembers the translator window's position and size between launches (M6),
/// persisted in UserDefaults. Pure Foundation/CoreGraphics so the unit tests
/// exercise it with an isolated UserDefaults suite; the SwiftUI view layer
/// decides whether a restored frame is still on screen.
final class WindowFrameStore: @unchecked Sendable {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = "translatorWindowFrame") {
        self.defaults = defaults
        self.key = key
    }

    /// Saves a window frame. Invalid frames (zero/negative/NaN size or origin)
    /// are ignored so a corrupt value can never be restored.
    func save(_ frame: CGRect) {
        guard frame.width > 0, frame.height > 0,
              frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width.isFinite, frame.height.isFinite else { return }
        let stored = StoredWindowFrame(x: frame.origin.x, y: frame.origin.y,
                                      width: frame.width, height: frame.height)
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: key)
        }
    }

    /// The last saved frame, or nil when nothing valid was stored.
    func load() -> CGRect? {
        guard let data = defaults.data(forKey: key),
              let stored = try? JSONDecoder().decode(StoredWindowFrame.self, from: data),
              stored.width > 0, stored.height > 0,
              stored.x.isFinite, stored.y.isFinite,
              stored.width.isFinite, stored.height.isFinite else { return nil }
        return CGRect(x: stored.x, y: stored.y, width: stored.width, height: stored.height)
    }

    /// Forgets the saved frame.
    func clear() {
        defaults.removeObject(forKey: key)
    }
}
