import AppKit
import Kit
import Observation
import QotaFolioKit

/// What the app reaches of the Mac: the network, the Keychain, the browser, the notification centre,
/// the login item, the updater, the clock and 1.0.0's files. `ProductionAppRuntime`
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
    let launchAtLogin: any LoginAtStartupControlling
    /// The updater, or what Settings shows in a build that has none.
    let updates: AppUpdates
    /// The folder of version 1.0.0's files, which the migration reads until one has finished. The app takes the email
    /// addresses, and each account that a person removes, out of the Mac's own and out of the older folder of the builds
    /// before 1.0.0. A recording's is only read.
    let legacyFiles: LegacyFiles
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
            // Only the release identity has a login item: a development build never opens at login.
            launchAtLogin: SMAppServiceLoginAtStartupAdapter(
                source: identity.bundleID == AppIdentity.productionBundleID ? MainAppLoginItemServiceSource() : NoLoginItemServiceSource()),
            // Only the release identity updates itself, as only it has a login item: a development build would replace
            // itself with the public release, in silence, when the release's build is the higher.
            updates: identity.bundleID == AppIdentity.productionBundleID ? .sparkle(Updater()) : .standIn(NoUpdater()),
            legacyFiles: .left(identity.legacyFilesFolder(home: .homeDirectory),
                               earlier: identity.legacySandboxFolder(home: .homeDirectory)),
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

/// What a build has for updates. The release identity has the updater, Sparkle as the app runs it, which starts, says
/// whether this copy updates itself and has a line in the Health list. A development build and a lane have none, and
/// Settings' Updates tab and the menu show a stand-in that asks no server: a development build's `NoUpdater`, and the
/// stage's `StageUpdater`. A lane whose launch sets `QOTAFOLIO_UPDATER=sparkle` has the updater, as the release has.
@MainActor
enum AppUpdates {
    case sparkle(Updater)
    case standIn(any SettingsUpdating)

    /// What Settings' Updates tab and the menu show.
    var shown: any SettingsUpdating {
        switch self {
        case .sparkle(let updater): updater
        case .standIn(let shown): shown
        }
    }

    var updater: Updater? {
        guard case .sparkle(let updater) = self else { return nil }
        return updater
    }
}

/// The updater of a development build, which never updates itself, so it never replaces itself with the release:
/// Settings' Updates tab says so, the menu's "Check for Updates…" is off, and the Health list has no line for updates.
@MainActor @Observable
final class NoUpdater: SettingsUpdating {
    let updateCheckAvailability = UpdateCheckAvailability.notInThisBuild
    var isAutomatic = false
    func checkForUpdates() {}
}
