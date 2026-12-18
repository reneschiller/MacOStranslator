import Foundation
import Combine

/// M9: configuration and abstraction for automatic updates via the Sparkle
/// framework. This file deliberately does NOT import Sparkle, so it is compiled
/// into both the app and the test target; the Sparkle-backed implementation
/// lives in SparkleUpdater.swift (app target only), and tests use a mock.

/// Where the app reads its list of available updates from (M9).
///
/// The appcast is a repo-hosted file on the default branch, so the URL is
/// stable across releases: every release updates `appcast.xml` in the repo
/// and attaches it to its GitHub Release as well.
enum UpdateFeed {
    static let urlString = "https://raw.githubusercontent.com/reneschiller/MacOStranslator/main/appcast.xml"
    static let url = URL(string: urlString)!
}

/// The Sparkle EdDSA public key (M9). It is embedded in the app's Info.plist as
/// `SUPublicEDKey` (see the INFOPLIST_KEY_SUPublicEDKey build setting), so the
/// app only accepts updates signed with the matching PRIVATE key. The private
/// key is stored ONLY outside the repository (the owner's macOS Keychain, with
/// a file backup at ~/.sparkle/MacOStranslator/sparkle_private_key.txt) and is
/// never committed; losing it means updates can no longer be signed.
enum UpdateSigning {
    /// Base64 of the 32-byte Ed25519 public key.
    static let publicEDKey = "rpWsXU8dC0xXgVAipOKfG9WlFZunmsXDWRKQ1FSCo4Y="

    /// A valid Sparkle public key is the base64 encoding of a 32-byte Ed25519 key.
    static func isValidPublicKey(_ base64: String) -> Bool {
        guard let data = Data(base64Encoded: base64), data.count == 32 else { return false }
        return true
    }

    /// A Sparkle EdDSA signature is 64 bytes, base64 encoded (88 chars).
    static func isValidSignature(_ base64: String) -> Bool {
        guard let data = Data(base64Encoded: base64), data.count == 64 else { return false }
        return true
    }
}

/// The spec-required defaults for the Updates preferences (M9): both on.
enum UpdateSettingsDefaults {
    static let automaticallyChecksForUpdates = true
    static let automaticallyDownloadsUpdates = true
}

/// The testable contract of the Preferences "Updates" section: the two
/// standard Sparkle toggles and a manual "check now". In the app, the section
/// binds to a live pass-through of the shared SPUUpdater's real properties
/// (`automaticallyChecksForUpdates`, `automaticallyDownloadsUpdates`,
/// `checkForUpdates`), which Sparkle persists in its standard defaults; this
/// protocol mirrors that surface so tests can use a mock and no update
/// machinery runs inside the test suite. Main-actor isolated like the rest
/// of the app's UI-facing objects.
@MainActor
protocol UpdateSettingsControlling {
    /// "Check for updates automatically" (Sparkle checks on its default schedule).
    var automaticallyChecksForUpdates: Bool { get set }
    /// "Install updates automatically" (download in the background, install on quit).
    var automaticallyDownloadsUpdates: Bool { get set }
    /// The "Check for updates now" button.
    func checkForUpdatesNow()
}
