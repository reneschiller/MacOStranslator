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

/// The spec-required defaults for the Updates preferences: automatic update
/// CHECKS are on by default; automatic INSTALL is permanently off (issue #4) —
/// an update is installed only when the user clicks install in Sparkle's
/// update dialog.
enum UpdateSettingsDefaults {
    static let automaticallyChecksForUpdates = true
    static let automaticallyDownloadsUpdates = false
}

/// The testable contract of the Preferences "Updates" section: the
/// "check for updates automatically" toggle and a manual "check now".
/// (Issue #4: there is no auto-install toggle anymore — Sparkle must never
/// download/install silently; the Sparkle-backed implementation forces
/// `automaticallyDownloadsUpdates` off at launch, see SparkleUpdater.swift.)
/// In the app, the section binds to a live pass-through of the shared
/// SPUUpdater's real properties (`automaticallyChecksForUpdates`,
/// `checkForUpdates`), which Sparkle persists in its standard defaults; this
/// protocol mirrors that surface so tests can use a mock and no update
/// machinery runs inside the test suite. Main-actor isolated like the rest
/// of the app's UI-facing objects.
@MainActor
protocol UpdateSettingsControlling {
    /// "Check for updates automatically" (Sparkle checks on its default schedule).
    var automaticallyChecksForUpdates: Bool { get set }
    /// The "Check for updates now" button.
    func checkForUpdatesNow()
}

/// M10: one published release as described by an item in the update feed
/// (appcast.xml): the version (`sparkle:shortVersionString`) and the build
/// number (`sparkle:version`).
struct AvailableUpdate: Equatable {
    let version: String
    let build: String

    /// "1.1.0 (build 3)" — the same format AppVersion uses everywhere (M10).
    var displayString: String {
        AppVersion.displayString(version: version, build: build)
    }

    /// Sparkle's update comparison: the version first (numerically, component
    /// by component, so 1.10.0 is newer than 1.9.0), then the build number.
    func isNewer(than other: AvailableUpdate) -> Bool {
        let a = version.split(separator: ".").compactMap { Int($0) }
        let b = other.version.split(separator: ".").compactMap { Int($0) }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0
            let y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return (Int(build) ?? 0) > (Int(other.build) ?? 0)
    }
}

/// M10: parses an appcast (Sparkle update feed) and picks the newest item.
/// Pure Foundation, so it is fully unit-testable without any network.
enum AppcastParser {
    /// The newest item in the given appcast XML data, or nil when the feed
    /// is malformed or carries no usable item.
    static func newestUpdate(from data: Data) -> AvailableUpdate? {
        let delegate = AppcastDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        var newest: AvailableUpdate?
        for item in delegate.items where newest == nil || item.isNewer(than: newest!) {
            newest = item
        }
        return newest
    }

    /// XMLParser delegate that collects every item's sparkle:shortVersionString
    /// and sparkle:version.
    private final class AppcastDelegate: NSObject, XMLParserDelegate {
        private(set) var items: [AvailableUpdate] = []
        private var currentVersion: String?
        private var currentBuild: String?
        private var elementText = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?,
                    attributes attributeDict: [String: String] = [:]) {
            elementText = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            elementText += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String,
                    namespaceURI: String?, qualifiedName qName: String?) {
            let text = elementText.trimmingCharacters(in: .whitespacesAndNewlines)
            switch elementName {
            case "sparkle:shortVersionString", "shortVersionString":
                currentVersion = text.isEmpty ? nil : text
            case "sparkle:version", "version":
                // Only the item-level sparkle:version is the build number; the
                // rss-level version="2.0" attribute is not an element text.
                currentBuild = text.isEmpty ? nil : text
            case "item":
                if let version = currentVersion, let build = currentBuild {
                    items.append(AvailableUpdate(version: version, build: build))
                }
                currentVersion = nil
                currentBuild = nil
            default:
                break
            }
        }
    }
}

/// Issue #5: remembers the update that the latest update check found (if any)
/// together with the actions that install or skip it, so that (a) a popup can
/// ask the user instantly and (b) Preferences can offer an "Install update"
/// button. Deliberately Sparkle-free, so the test suite can drive it with plain
/// closures and no update machinery runs inside the tests.
@MainActor
final class PendingUpdateStore: ObservableObject {
    /// The update found by the most recent check, or nil when none is pending.
    @Published private(set) var pendingUpdate: AvailableUpdate?

    private var installAction: (() -> Void)?
    private var skipAction: (() -> Void)?

    /// Records a newly found update and the actions behind the popup's
    /// "Install" / "Skip" buttons. Called every time a check finds an update.
    func updateFound(_ update: AvailableUpdate, install: @escaping () -> Void, skip: @escaping () -> Void) {
        pendingUpdate = update
        installAction = install
        skipAction = skip
    }

    /// True when a detected update is waiting for the user's decision.
    var hasPendingUpdate: Bool { pendingUpdate != nil }

    /// Triggers installation of the pending update (the popup's "Install" and
    /// the Preferences "Install update" button both call this). The action runs
    /// at most once; afterwards no update is pending anymore.
    func installPendingUpdate() {
        guard let action = installAction else { return }
        installAction = nil
        skipAction = nil
        pendingUpdate = nil
        action()
    }

    /// Skips the pending update (the popup's "Skip" button): the skip action
    /// runs at most once and no update remains pending.
    func skipPendingUpdate() {
        guard let action = skipAction else { return }
        installAction = nil
        skipAction = nil
        pendingUpdate = nil
        action()
    }

    /// Forgets a pending update without running any action (e.g. the update
    /// was installed through another path).
    func clear() {
        installAction = nil
        skipAction = nil
        pendingUpdate = nil
    }
}

/// M10: where the Preferences "Updates" section reads the newest available
/// version from. The real implementation downloads the appcast feed; tests use
/// a mock, so no network runs inside the test suite.
protocol UpdateFeedInfoProviding {
    func newestAvailableUpdate(completion: @escaping (AvailableUpdate?) -> Void)
}

/// The real feed reader (M10): downloads the repo-hosted appcast.xml
/// (UpdateFeed.url) and parses its newest item.
final class AppcastFeedInfo: UpdateFeedInfoProviding {
    func newestAvailableUpdate(completion: @escaping (AvailableUpdate?) -> Void) {
        URLSession.shared.dataTask(with: UpdateFeed.url) { data, _, _ in
            completion(data.flatMap { AppcastParser.newestUpdate(from: $0) })
        }.resume()
    }
}

/// M10: observable model behind the "current version" / "newest available
/// version" lines in Preferences → Updates.
@MainActor
final class UpdateFeedInfoModel: ObservableObject {
    /// The newest version the update feed knows about, once loaded.
    @Published private(set) var newestAvailable: AvailableUpdate?
    private let feed: UpdateFeedInfoProviding

    init(feed: UpdateFeedInfoProviding = AppcastFeedInfo()) {
        self.feed = feed
    }

    /// (Re)downloads the feed and updates `newestAvailable`.
    func refresh() {
        feed.newestAvailableUpdate { [weak self] update in
            Task { @MainActor in self?.newestAvailable = update }
        }
    }
}
