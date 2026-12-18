import Foundation
import Sparkle

/// M9: the app's automatic-update controller, backed by the Sparkle framework
/// (SPUStandardUpdaterController — Sparkle handles checking, downloading, and
/// installing updates; no custom downloader). The feed URL and the EdDSA public
/// key come from the app's Info.plist (SUFeedURL / SUPublicEDKey), so Sparkle
/// picks them up on its own.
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
    /// toggles DIRECTLY to this object's real properties
    /// (`automaticallyChecksForUpdates`, `automaticallyDownloadsUpdates`),
    /// which Sparkle persists in its standard defaults (SUEnableAutomaticChecks
    /// / SUEnableAutomaticDownload). Binding to the real properties — instead of
    /// a cached snapshot — is what makes the first-run "automatically update"
    /// popup choice show up in Preferences and makes the toggles change Sparkle's
    /// actual behavior (M9 owner-reported bug).
    var updater: SPUUpdater { controller.updater }

    init() {
        self.controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }
}
