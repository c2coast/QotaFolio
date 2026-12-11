import Foundation

/// Every name this app owns, derived from the one thing that decides them all: the bundle identifier.
///
/// The Keychain service, the group, the preferences domain and every place on disk follow from it, so
/// no refactor can change one and leave the user's data under a name nothing reads any more. A Debug
/// build carries `net.c2coast.QotaFolio.dev`, so it gets its own of each, and a developer can run what
/// they built without touching the installed app.
///
/// `app/main/tests/AppIdentityTests.swift` pins the release names against the ones version 1.0.0 used.
/// That test is what stands between a tidy-up and two accounts that have to sign in again.
public nonisolated struct AppIdentity: Equatable, Sendable {
    /// The identifier the shipping app is signed and distributed under.
    public static let productionBundleID = "net.c2coast.QotaFolio"

    /// The Apple Developer team the shipping app is signed by.
    ///
    /// The one thing besides the bundle identifier that names a place. macOS requires an App Group to
    /// carry its team's prefix, so the team is part of the group's name and cannot be derived.
    public static let shippingTeamIdentifier = "NCCKY76LD4"

    /// The Info.plist key naming the team a build was signed by.
    ///
    /// It carries `$(DEVELOPMENT_TEAM)`, the same build setting `app/main/QotaFolio.entitlements` spells
    /// the App Group with, so whoever builds this is signed for a group their own build can open.
    public static let teamIdentifierKey = "QotaFolioTeamIdentifier"

    public let bundleID: String
    public let teamIdentifier: String

    public init(bundleID: String, teamIdentifier: String = AppIdentity.shippingTeamIdentifier) {
        self.bundleID = bundleID
        self.teamIdentifier = teamIdentifier
    }

    /// The identity a bundle declares: the bundle it is, and the team it was signed by. A bundle that declares no
    /// identifier has none, and is never taken for the release: a binary run outside its bundle would otherwise
    /// open the release's sign-ins and store.
    public init?(bundle: Bundle) {
        guard let bundleID = bundle.bundleIdentifier, !bundleID.isEmpty else { return nil }
        let team = (bundle.object(forInfoDictionaryKey: Self.teamIdentifierKey) as? String).flatMap { $0.isEmpty ? nil : $0 }
        self.init(bundleID: bundleID, teamIdentifier: team ?? Self.shippingTeamIdentifier)
    }

    /// This process's identity. A process with no bundle identifier refuses to start here, at its first use of a
    /// name, before it has read or written anything.
    public static let current: AppIdentity = {
        guard let identity = AppIdentity(bundle: .main) else { refuseToStart() }
        return identity
    }()

    private static func refuseToStart() -> Never {
        FileHandle.standardError.write(Data((
            "QotaFolio has no bundle identifier, so it has no identity of its own. Run it from inside its app, " +
            "such as /Applications/QotaFolio.app.\n"
        ).utf8))
        exit(78)  // EX_CONFIG
    }

    /// The Keychain service every OAuth credential item is filed under. Remove My Data deletes the
    /// service whole.
    public var keychainService: String { "\(bundleID).oauth-token-set" }

    /// The App Group whose container holds the catalog and the history of version 1.0.0, which the
    /// migration reads once into the store.
    public var appGroupIdentifier: String { "\(teamIdentifier).group.\(bundleID)" }

    /// The `UserDefaults` domain, which for an app is its bundle identifier.
    public var preferencesDomain: String { bundleID }

    /// The status item's `autosaveName`, under which AppKit records its place in the menu bar.
    public var statusItemAutosaveName: String { "\(bundleID).status-item" }

    /// The single-instance lease, in the support folder.
    public func leaseFile(home: URL) -> URL {
        home.appending(path: supportFolderPath + "/single-instance.lock", directoryHint: .notDirectory)
    }

    /// The Recorder's store, `history.sqlite`, in the support folder: the accounts, the readings, the
    /// askings and the watch spans. Remove My Data takes it with the folder, once the store is closed.
    public func historyStore(home: URL) -> URL {
        home.appending(path: supportFolderPath + "/history.sqlite", directoryHint: .notDirectory)
    }

    /// The hub's socket, `hub.sock`, in the support folder: a Claude Code session posts to it, and `qota`
    /// asks the Room through it. A socket's path holds at most 103 bytes, which a lane's name must leave room for.
    public func hubSocket(home: URL) -> URL {
        home.appending(path: supportFolderPath + "/hub.sock", directoryHint: .notDirectory)
    }

    /// The folder of version 1.0.0's files in the App Group's container: its catalog and its two books
    /// of history, which the migration reads into the store. The app writes none of them and leaves
    /// them where they are, so 1.0.0 put back reads them as it left them. Only Remove My Data deletes
    /// them, with the rest of `ownedPlaces`.
    public func legacyFilesFolder(home: URL) -> URL {
        home.appending(path: legacyFilesPath, directoryHint: .isDirectory)
    }

    /// The preferences file of version 1.0.0, which macOS kept inside its sandbox container.
    public func legacyPreferencesFile(home: URL) -> URL {
        home.appending(path: legacyDataPath + "/" + preferencesPath, directoryHint: .notDirectory)
    }

    /// Every place Remove My Data takes away: what this build writes outside the sandbox, the same
    /// places inside version 1.0.0's container, and the group's files and preferences.
    ///
    /// Never the container itself: its `Data` folder holds links to the user's own Desktop, Documents and
    /// Downloads.
    public func ownedPlaces(home: URL) -> [URL] {
        let outside = [
            supportFolderPath,
            "Library/Caches/\(bundleID)",
            "Library/HTTPStorages/\(bundleID)",
            "Library/HTTPStorages/\(bundleID).binarycookies",
            preferencesPath,
        ]
        let group = "Library/Group Containers/\(appGroupIdentifier)/Library"
        let paths = outside + outside.map { legacyDataPath + "/" + $0 } + [
            legacyFilesPath,
            "\(group)/Preferences/\(appGroupIdentifier).plist",
        ]
        return paths.map { home.appending(path: $0) }
    }

    private var legacyFilesPath: String { "Library/Group Containers/\(appGroupIdentifier)/Library/Application Support/QotaFolio" }
    private var supportFolderPath: String { "Library/Application Support/\(bundleID)" }
    private var preferencesPath: String { "Library/Preferences/\(preferencesDomain).plist" }
    private var legacyDataPath: String { "Library/Containers/\(bundleID)/Data" }
}
