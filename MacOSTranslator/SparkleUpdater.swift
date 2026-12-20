import Foundation
import AppKit
import Sparkle

/// Issue #5: a user driver that wraps Sparkle's standard driver but replaces the
/// "update found" alert with our own popup, which is shown immediately whenever
/// a check (automatic or manual) detects a new version and asks the user to
/// install or skip. All other update UI (download progress, install progress,
/// errors) is forwarded to Sparkle's standard driver unchanged.
///
/// Why not just the standard driver: for a menu bar (background) app the
/// standard driver shows its update alert behind other windows / without
/// activating the app, so users never see it. Our popup activates the app and
/// runs modally, so it is always in front.
///
/// The found update is also recorded in the shared `PendingUpdateStore`, so
/// Preferences → Updates can offer an "Install update" button that triggers the
/// installation.
@MainActor
final class UpdatePromptUserDriver: NSObject, SPUUserDriver {
    private let standard: SPUStandardUserDriver
    private let store: PendingUpdateStore

    init(store: PendingUpdateStore) {
        self.store = store
        self.standard = SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        super.init()
    }

    /// Called by Sparkle whenever a check (scheduled/background or user
    /// initiated) finds a valid update. Shows the install/skip popup right away.
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let update = AvailableUpdate(version: appcastItem.displayVersionString, build: appcastItem.versionString)
        store.updateFound(update, install: { reply(.install) }, skip: { reply(.skip) })

        let alert = NSAlert()
        alert.messageText = "A new version of MacOSTranslator is available"
        alert.informativeText = "Version \(update.displayString) is ready. Install it now, or skip this version?"
        alert.addButton(withTitle: "Install Update") // first button = default
        alert.addButton(withTitle: "Skip This Version")
        alert.alertStyle = .informational
        // Bring our menu bar app to the front so the popup is actually seen.
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            store.installPendingUpdate()
        } else {
            store.skipPendingUpdate()
        }
    }

    // MARK: - Forwarding to Sparkle's standard driver

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        standard.show(request, reply: reply)
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        standard.showUserInitiatedUpdateCheck(cancellation: cancellation)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        standard.showUpdateReleaseNotes(with: downloadData)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {
        standard.showUpdateReleaseNotesFailedToDownloadWithError(error)
    }

    func showUpdateNotFoundWithError(_ error: Error) async {
        await standard.showUpdateNotFoundWithError(error)
    }

    func showUpdaterError(_ error: Error) async {
        await standard.showUpdaterError(error)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        standard.showDownloadInitiated(cancellation: cancellation)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        standard.showDownloadDidReceiveExpectedContentLength(expectedContentLength)
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        standard.showDownloadDidReceiveData(ofLength: length)
    }

    func showDownloadDidStartExtractingUpdate() {
        standard.showDownloadDidStartExtractingUpdate()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        standard.showExtractionReceivedProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        standard.showReady(toInstallAndRelaunch: reply)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        standard.showInstallingUpdate(withApplicationTerminated: applicationTerminated, retryTerminatingApplication: retryTerminatingApplication)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool) async {
        await standard.showUpdateInstalledAndRelaunched(relaunched)
    }

    func dismissUpdateInstallation() {
        standard.dismissUpdateInstallation()
    }

    func showUpdateInFocus() {
        standard.showUpdateInFocus()
    }
}

/// The app's update controller, backed by the Sparkle framework. The feed URL
/// and the EdDSA public key come from the app's Info.plist (SUFeedURL /
/// SUPublicEDKey), so Sparkle picks them up on its own.
///
/// Issue #4: the app only CHECKS for updates automatically. Automatic
/// download/install is permanently disabled — `init` forces
/// `automaticallyDownloadsUpdates` off, so even Sparkle's first-run popup
/// choice ("automatically update and install") or an old stored default cannot
/// make Sparkle quit-and-install silently.
///
/// Issue #5: update detection goes through `UpdatePromptUserDriver`, which shows
/// an install/skip popup immediately whenever a check finds a new version, and
/// records it in `promptStore` so Preferences can offer an "Install update"
/// button.
///
/// The controller must be created on the main thread and kept alive for the
/// lifetime of the app; AppDelegate creates the shared instance in
/// applicationDidFinishLaunching.
@MainActor
final class SparkleUpdateController {
    /// The one shared instance, created by AppDelegate at launch.
    static var shared: SparkleUpdateController!

    /// The shared updater. The Preferences "Updates" section binds its
    /// "Check for updates automatically" toggle DIRECTLY to this object's real
    /// property (`automaticallyChecksForUpdates`), which Sparkle persists in
    /// its standard defaults (SUEnableAutomaticChecks). Binding to the real
    /// property — instead of a cached snapshot — is what makes the first-run
    /// popup choice show up in Preferences and makes the toggle change
    /// Sparkle's actual behavior (M9 owner-reported bug).
    let updater: SPUUpdater

    /// Issue #5: the update found by the latest check, if any; drives the
    /// install/skip popup and the Preferences "Install update" button.
    let promptStore: PendingUpdateStore

    private let userDriver: UpdatePromptUserDriver

    init() {
        let store = PendingUpdateStore()
        let driver = UpdatePromptUserDriver(store: store)
        self.promptStore = store
        self.userDriver = driver
        self.updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: nil)
        // The updater must be started to schedule automatic update checks.
        _ = try? updater.start()
        // Issue #4: never auto-download/auto-install. Updates install only via
        // the user's click (popup or Preferences button).
        updater.automaticallyDownloadsUpdates = false
        scheduleLaunchUpdateCheck()
    }

    /// Owner-reported: Sparkle's own schedule only checks once a day (and at
    /// launch only when overdue), so a freshly published version could go
    /// unnoticed until the next day. Run an automatic update check shortly
    /// after every app launch instead: when it detects a new version, our user
    /// driver's install/skip popup appears right away.
    private func scheduleLaunchUpdateCheck() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self else { return }
            guard updater.automaticallyChecksForUpdates,
                  updater.canCheckForUpdates,
                  !updater.sessionInProgress else { return }
            updater.checkForUpdatesInBackground()
        }
    }
}
