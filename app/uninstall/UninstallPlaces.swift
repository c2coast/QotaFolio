import ClaudeCode
import Foundation
import QotaFolioModel

/// Uninstall's table: every place QotaFolio puts on a Mac, with how each goes. Uninstall QotaFolio…, in Settings, runs
/// the table after it has stopped the polling and deleted the sign-ins, and before it unregisters the login item,
/// which are the app's live objects and not places. Each place has its own deadline there. The person quits the app
/// from Uninstall's end: it does not quit by itself. A lane's errand runs the same table, and `qfv uninstall` lists every
/// place by the lane's identity afterwards.
///
/// The table, in the order it runs:
///
/// 1. `files`: what this build writes outside the sandbox, the preferences file among them, the same places inside
///    version 1.0.0's container, and the group's files and preferences, as `AppIdentity.ownedPlaces` lists them.
/// 2. `preferences`: the app's preferences domain, and its file again. `cfprefsd` owns the file and answers the
///    domain's removal by writing it back empty, so the call the caller hands removes the domain and waits for that
///    write, and the file goes after it.
/// 3. `commandLink`: `~/.local/bin/qota`, when it is the release's and QotaFolio's.
/// 4. `claudeCodeLink`: `~/.claude/skills/qotafolio`, when it is QotaFolio's, in the home the launch connected.
/// 5. `claudeCodeData`: Claude Code's data folder for the plugin, when it is empty.
/// 6. `accessibility`: the app's entry under Privacy & Security, Accessibility, for its own identifier.
/// 7. `app`: the app's bundle, moved to the Trash. It runs last, after the revokes, because the running app reads
///    from its bundle until it quits.
///
/// Each place is tried whatever the ones before it did. A place that was never made is no failure. What it leaves,
/// and does not try: version 1.0.0's container stub, whose `Data` folder links to the person's own folders, and the
/// folders `~/.local` and `~/.local/bin`, where other programs live.
public nonisolated struct UninstallPlace: Sendable {
    public enum Kind: String, Sendable, CaseIterable {
        case files, preferences, commandLink, claudeCodeLink, claudeCodeData, accessibility, app
    }

    public let kind: Kind
    /// Where the place is on disk, for a listing. The Accessibility entry has no path, and neither has a place this
    /// build never makes: the command link outside the release, and Claude Code's places in a build that connects none.
    public let paths: [URL]
    private let removal: @Sendable () -> Bool

    init(_ kind: Kind, paths: [URL] = [], removal: @escaping @Sendable () -> Bool) {
        (self.kind, self.paths, self.removal) = (kind, paths, removal)
    }

    /// Removes the place. False only when something of QotaFolio's is still there.
    public func remove() -> Bool { removal() }
}

public nonisolated enum UninstallPlaces {
    /// What the table reaches of the Mac. The home folders and the app are paths, so a test hands its own. The three
    /// calls reach the system's services, so a test hands stand-ins and never reaches the person's settings.
    public struct Mac: Sendable {
        public var identity: AppIdentity
        /// The home folder of the app's own places.
        public var home: URL
        /// The home folder whose Claude Code the launch connected, or none when this build connects nothing.
        public var claudeHome: URL?
        /// The app's bundle.
        public var app: URL
        /// Removes a preferences domain by its name, and returns once `cfprefsd` has written what it keeps of it.
        public var removeDomain: @Sendable (String) -> Void
        /// Removes the Accessibility entry of an identifier, and says whether it went.
        public var resetAccess: @Sendable (String) -> Bool
        /// Moves a bundle to the Trash, and says whether it went.
        public var trash: @Sendable (URL) -> Bool

        public init(identity: AppIdentity, home: URL, claudeHome: URL?, app: URL,
                    removeDomain: @escaping @Sendable (String) -> Void,
                    resetAccess: @escaping @Sendable (String) -> Bool,
                    trash: @escaping @Sendable (URL) -> Bool) {
            (self.identity, self.home, self.claudeHome, self.app) = (identity, home, claudeHome, app)
            (self.removeDomain, self.resetAccess, self.trash) = (removeDomain, resetAccess, trash)
        }
    }

    /// The table, in the order it runs.
    public static func all(on mac: Mac) -> [UninstallPlace] {
        let (identity, home, claudeHome) = (mac.identity, mac.home, mac.claudeHome)
        let owned = identity.ownedPlaces(home: home)
        let preferences = home.appending(path: "Library/Preferences/\(identity.preferencesDomain).plist")
        return [
            UninstallPlace(.files, paths: owned) { removeWhole(owned) },
            UninstallPlace(.preferences, paths: [preferences]) {
                mac.removeDomain(identity.preferencesDomain)
                return removeWhole([preferences])
            },
            // Only the release keeps the command link, so another build names no path for it.
            UninstallPlace(.commandLink, paths: identity.bundleID == AppIdentity.productionBundleID ? [CommandLink.link(home: home)] : []) {
                CommandLink.remove(identity: identity, home: home)
            },
            UninstallPlace(.claudeCodeLink, paths: claudeHome.map { [ClaudeCodeLink.link(home: $0)] } ?? []) {
                guard let claudeHome else { return true }
                if case .failed = ClaudeCodeLink.apply(.remove, app: mac.app, home: claudeHome) { return false }
                return true
            },
            UninstallPlace(.claudeCodeData, paths: claudeHome.map { [ClaudeCodeLink.data(home: $0)] } ?? []) {
                claudeHome.map { ClaudeCodeLink.removeData(home: $0) } ?? true
            },
            UninstallPlace(.accessibility) { mac.resetAccess(identity.bundleID) },
            UninstallPlace(.app, paths: [mac.app]) { mac.trash(mac.app) },
        ]
    }

    /// Removes each file or folder that is there, and says whether every one went.
    private static func removeWhole(_ places: [URL]) -> Bool {
        let files = FileManager()
        var everythingWent = true
        for place in places where files.fileExists(atPath: place.path) {
            do {
                try files.removeItem(at: place)
            } catch {
                everythingWent = false
            }
        }
        return everythingWent
    }
}
