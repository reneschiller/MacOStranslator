import Foundation

/// The app's version (M8): read from the bundle's Info.plist
/// (`CFBundleShortVersionString`, which comes from MARKETING_VERSION in the
/// Xcode project) and shown at the bottom of the menu bar menu.
enum AppVersion {
    /// Formats the version line shown in the menu bar menu.
    static func menuTitle(for version: String) -> String {
        "MacOSTranslator \(version)"
    }

    /// The version string stored in the given bundle's Info.plist.
    /// Falls back to "0.0.0" if the bundle carries no version.
    static func versionString(in bundle: Bundle = .main) -> String {
        ((bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap { $0.isEmpty ? nil : $0 })
            ?? "0.0.0"
    }

    /// The full menu title, e.g. "MacOSTranslator 1.0.0".
    static func menuTitle(in bundle: Bundle = .main) -> String {
        menuTitle(for: versionString(in: bundle))
    }
}
