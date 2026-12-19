import Foundation
import Sparkle

/// The app's update controller, backed by the Sparkle framework
/// (SPUStandardUpdaterController — Sparkle handles checking, downloading, and
/// installing updates; no custom downloader). The feed URL and the EdDSA public
/// key come from the app's Info.plist (SUFeedURL / SUPublicEDKey), so Sparkle
/// picks them up on its own.
///
/// Issue #4: the app only CHECKS for updates automatically. Automatic
/// download/install is permanently disabled — `init` forces
/// `automaticallyDownloadsUpdates` off, so even Sparkle's first-run popup
/// choice ("automatically update and install") or an old stored default cannot
/// make Sparkle quit-and-install silently. An update is applied only when the
/// user clicks install in Sparkle's standard update dialog.
///
/// The controller must be created on the main thread and kept alive for the
/// lifetime of the app; AppDelegate creates the shared instance in
/// applicationDidFinishLaunching.
@MainActor
final class SparkleUpdateController {
    /// The one shared instance, created by AppDelegate at launch.
    static var shared: SparkleUpdateController!

    /// Sparkle's standard updater controller. Strong reference required.
    let controller: SPUStandardUpdaterController

    /// The shared updater itself. The Preferences "Updates" section binds its
    /// "Check for updates automatically" toggle DIRECTLY to this object's real
    /// property (`automaticallyChecksForUpdates`), which Sparkle persists in
    /// its standard defaults (SUEnableAutomaticChecks). Binding to the real
    /// property — instead of a cached snapshot — is what makes the first-run
    /// popup choice show up in Preferences and makes the toggle change
    /// Sparkle's actual behavior (M9 owner-reported bug).
    var updater: SPUUpdater { controller.updater }

    init() {
        self.controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        // Issue #4: never auto-download/auto-install. Updates install only via
        // the user's click in Sparkle's update dialog.
        controller.updater.automaticallyDownloadsUpdates = false
    }
}
