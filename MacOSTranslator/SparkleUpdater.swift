import Foundation
import Combine
import Sparkle

/// M9: the app's automatic-update controller, backed by the Sparkle framework
/// (SPUStandardUpdaterController — Sparkle handles checking, downloading, and
/// installing updates; no custom downloader). The feed URL and the EdDSA public
/// key come from the app's Info.plist (SUFeedURL / SUPublicEDKey build
/// settings), so Sparkle picks them up on its own.
///
/// The controller must be created on the main thread and kept alive for the
/// lifetime of the app; AppDelegate creates the shared instance in
/// applicationDidFinishLaunching.
@MainActor
final class SparkleUpdateController {
    /// The one shared instance, created by AppDelegate at launch.
    static var shared: SparkleUpdateController!

    /// The settings object the Preferences "Updates" section binds to.
    let settings: SparkleUpdateSettings

    /// Sparkle's standard updater controller. Strong reference required.
    let controller: SPUStandardUpdaterController

    init() {
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        self.controller = controller
        self.settings = SparkleUpdateSettings(updater: controller.updater)
    }
}

/// M9: adapts Sparkle's SPUUpdater to the `UpdateSettingsControlling` protocol
/// used by the Preferences "Updates" section. The @Published properties drive
/// the SwiftUI toggles and write through to Sparkle, which persists them in its
/// own UserDefaults keys (SUEnableAutomaticChecks / SUEnableAutomaticDownload).
@MainActor
final class SparkleUpdateSettings: UpdateSettingsControlling {
    private let updater: SPUUpdater

    @Published var automaticallyChecksForUpdates: Bool {
        didSet { updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates }
    }

    @Published var automaticallyDownloadsUpdates: Bool {
        didSet { updater.automaticallyDownloadsUpdates = automaticallyDownloadsUpdates }
    }

    init(updater: SPUUpdater) {
        self.updater = updater
        self.automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        self.automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
    }

    func checkForUpdatesNow() {
        updater.checkForUpdates()
    }
}
