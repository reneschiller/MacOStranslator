import Foundation

/// The app's version and build number (M8, extended in M10): read from the
/// bundle's Info.plist (`CFBundleShortVersionString` = MARKETING_VERSION and
/// `CFBundleVersion` = CURRENT_PROJECT_VERSION in the Xcode project) and shown
/// at the bottom of the menu bar menu, in the translator window's title bar,
/// and in Preferences → Updates.
enum AppVersion {
    /// "1.1.0 (build 3)" — the version plus the build number (M10).
    static func displayString(version: String, build: String) -> String {
        "\(version) (build \(build))"
    }

    /// Formats the version line shown in the menu bar menu and the window title.
    static func menuTitle(for version: String, build: String) -> String {
        "MacOSTranslator \(displayString(version: version, build: build))"
    }

    /// The version string stored in the given bundle's Info.plist.
    /// Falls back to "0.0.0" if the bundle carries no version.
    static func versionString(in bundle: Bundle = .main) -> String {
        ((bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap { $0.isEmpty ? nil : $0 })
            ?? "0.0.0"
    }

    /// The build number stored in the given bundle's Info.plist (M10).
    /// Falls back to "0" if the bundle carries no build number.
    static func buildString(in bundle: Bundle = .main) -> String {
        ((bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap { $0.isEmpty ? nil : $0 })
            ?? "0"
    }

    /// The version with its build number, e.g. "1.1.0 (build 3)" (M10).
    static func versionWithBuild(in bundle: Bundle = .main) -> String {
        displayString(version: versionString(in: bundle), build: buildString(in: bundle))
    }

    /// The full menu title / window title, e.g. "MacOSTranslator 1.1.0 (build 3)" (M10).
    static func menuTitle(in bundle: Bundle = .main) -> String {
        menuTitle(for: versionString(in: bundle), build: buildString(in: bundle))
    }
}
