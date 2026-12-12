import AppKit
import Observation
import QotaFolioCore
import QotaFolioKit

/// What the app reaches of the Mac: the network, the Keychain, the browser, the notification centre,
/// the screen probe, the login item, the updater, the clock and 1.0.0's files. `ProductionAppRuntime`
/// is built on them, and nothing above them knows which ones it was handed: the Mac's, or, in a Debug
/// build under a lane, the stage's.
@MainActor
struct AppEdges {
    let clock: AppClock
    /// The one transport. Every provider request reaches it through the endpoint guard.
    let network: any CancellableHTTPTransport
    /// Where the vault keeps the sign-ins.
    let itemStore: any CredentialItemStore
    let browser: any BrowserOpening
    let alertCenter: any AlertCenter
    let screenProbe: any ScreenWatcherProbing
    let launchAtLogin: any LoginAtStartupControlling
    /// What Settings' Updates tab and the menu show. The release identity's is `Updater`, Sparkle as the app runs it,
    /// and only it starts and says whether this copy updates itself. A development build's is `NoUpdater`, and the
    /// stage's shows the tab and asks no server.
    let updater: any SettingsUpdating
    /// The folder of version 1.0.0's files, which the migration reads until one has finished.
    let legacyFiles: URL
    /// The home folder whose Claude Code the app connects, `~/.claude/skills/qotafolio`: the person's own for the
    /// release identity, and none for a development build, which never touches the real `~/.claude`. A Debug build
    /// may name a scratch folder in `QOTAFOLIO_CLAUDE_HOME`, as a lane's launch does.
    var claudeHome: URL?
    #if DEBUG
    /// What the photographer does over the runtime. Only the stage's edges carry it.
    var photography: Photographer.Options?
    #endif

    /// The Mac's own: URLSession, the login Keychain under the identity's service, the workspace,
    /// the system's notifications, the window server, the login item, Sparkle and the Mac's clock.
    static func mac(identity: AppIdentity) -> AppEdges {
        AppEdges(
            clock: .mac,
            network: CancellableURLSessionTransport(),
            // The service name is the identity's, so a build with an identity of its own cannot reach
            // the installed app's items.
            itemStore: KeychainTokenStore(service: identity.keychainService),
            browser: WorkspaceBrowserOpener(),
            alertCenter: UserNotificationAlertCenter(),
            screenProbe: SkyLightScreenWatcherProbe(),
            // Only the release identity has a login item: a development build never opens at login.
            launchAtLogin: SMAppServiceLoginAtStartupAdapter(
                source: identity.bundleID == AppIdentity.productionBundleID ? MainAppLoginItemServiceSource() : NoLoginItemServiceSource()),
            // Only the release identity updates itself, as only it has a login item: a development build would replace
            // itself with the public release, in silence, when the release's build is the higher.
            updater: identity.bundleID == AppIdentity.productionBundleID ? Updater() as any SettingsUpdating : NoUpdater(),
            legacyFiles: identity.legacyFilesFolder(home: .homeDirectory),
            claudeHome: claudeHome(identity: identity, environment: ProcessInfo.processInfo.environment)
        )
    }

    /// The release's own home, or the scratch folder a Debug build's launch names, or none.
    static func claudeHome(identity: AppIdentity, environment: [String: String]) -> URL? {
        if identity.bundleID == AppIdentity.productionBundleID { return .homeDirectory }
        #if DEBUG
        if let folder = environment["QOTAFOLIO_CLAUDE_HOME"], folder.hasPrefix("/") {
            return URL(fileURLWithPath: folder, isDirectory: true)
        }
        #endif
        return nil
    }
}

/// The updater of a development build, which never updates itself: Settings' Updates tab says that this copy cannot
/// update itself, the menu's "Check for Updates…" is off, and the Health list has no line for updates.
@MainActor @Observable
final class NoUpdater: SettingsUpdating {
    let updateCheckAvailability = UpdateCheckAvailability.unavailable
    var isAutomatic = false
    func checkForUpdates() {}
}
