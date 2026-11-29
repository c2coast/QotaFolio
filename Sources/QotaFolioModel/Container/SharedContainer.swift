import Foundation

/// The file this app still writes in the one place everything that reads it can reach.
///
/// The app and the `qota` command are separate processes. Version 1.0.0 put its files in the App
/// Group container so that every one of its processes could reach them. Its two books of history,
/// `usage-history.json` and `usage-snapshots.json`, are still there, and the migration reads them
/// once into the store; nothing writes them now.
public nonisolated enum SharedFile: String, CaseIterable, Sendable {
    /// The accounts: names, providers, order. No secrets — those are in the Keychain.
    case catalog

    public var leafName: String {
        switch self {
        case .catalog: "catalog.json"
        }
    }

    /// The most this build will read, so nothing allocates a file it would then refuse. Each
    /// number is the one its own reader applies.
    public var maximumBytes: Int {
        switch self {
        case .catalog: AccountCatalogCodec.maximumBytes
        }
    }
}

/// Where the files of the App Group are, resolved once for whoever is asking.
///
/// **Two ways to the same directory, and that is the point.** A sandboxed process asks
/// `containerManagerd` through `containerURL(forSecurityApplicationGroupIdentifier:)`, which
/// is also what creates the container and its `Library` tree. A process that is not sandboxed
/// — a test, or `qota` run from a shell — gets `nil` from that call and takes the path
/// directly. The path is not a guess: it is the one `containerManagerd` hands out, so both
/// branches name the same bytes on the same disk. The old derivation had to guard against
/// `ENABLE_APP_SANDBOX` going missing and Foundation quietly answering `~/Library/Application
/// Support` instead of the container; here there is no second answer to guard against.
///
/// **The group identifier carries the team prefix.** macOS requires `TEAMID.group.…` on this
/// platform, and the plain `group.…` form resolves to a container root the system treats as
/// protected. `AppIdentity.appGroupIdentifier` spells it, once.
public nonisolated struct SharedContainer: Equatable, Sendable {
    /// The directory the files sit in, under `Library/Application Support`. Not the
    /// bundle identifier: the group identifier already carries that, and this is a path a
    /// person types into Terminal.
    public static let ownedDirectoryName = "QotaFolio"

    public enum ResolutionError: Error, Equatable, Sendable {
        /// The group container could neither be reached nor created. Either this build is not
        /// signed with `com.apple.security.application-groups`, or its entitlement names a
        /// different group from the one `AppIdentity` derives.
        case groupContainerUnavailable
    }

    /// `~/Library/Group Containers/<group>` — what `containerURL(…)` answers.
    public let rootURL: URL

    /// `<group>/Library/Application Support` — the trusted anchor the file stores walk from.
    /// `containerManagerd` creates this for a sandboxed process; this type creates it for
    /// everyone else.
    public let applicationSupportURL: URL

    /// `<group>/Library/Application Support/QotaFolio` — where the files live.
    public let directoryURL: URL

    public init(rootURL: URL) {
        self.rootURL = rootURL.standardizedFileURL
        applicationSupportURL = self.rootURL
            .appending(path: "Library/Application Support", directoryHint: .isDirectory)
        directoryURL = applicationSupportURL
            .appending(path: Self.ownedDirectoryName, directoryHint: .isDirectory)
    }

    public func url(for file: SharedFile) -> URL {
        directoryURL.appending(path: file.leafName, directoryHint: .notDirectory)
    }

    /// The path a file store hands `CatalogLocation`: relative to `applicationSupportURL`.
    public static func relativePath(for file: SharedFile) -> String {
        "\(ownedDirectoryName)/\(file.leafName)"
    }

    /// This process's group container, with its `Library/Application Support` in place.
    ///
    /// `create` exists because a reader has no business making directories: `qota status`
    /// asking where the files are should not leave a tree behind when the app has never run.
    /// The app's own stores pass `true`, once, at the point they would have created it anyway.
    public static func resolve(
        identity: AppIdentity = .current,
        fileManager: FileManager = .default,
        create: Bool = true
    ) throws -> SharedContainer {
        let container = SharedContainer(rootURL: try groupRootURL(
            identity: identity,
            fileManager: fileManager
        ))

        if create {
            do {
                try fileManager.createDirectory(
                    at: container.applicationSupportURL,
                    withIntermediateDirectories: true
                )
            } catch {
                throw ResolutionError.groupContainerUnavailable
            }
        }
        return container
    }

    private static func groupRootURL(
        identity: AppIdentity,
        fileManager: FileManager
    ) throws -> URL {
        if let url = fileManager.containerURL(
            forSecurityApplicationGroupIdentifier: identity.appGroupIdentifier
        ) {
            // The one thing worth checking: that the answer is this group's container and not
            // some other directory. A mismatch means the entitlement and `AppIdentity` have
            // drifted apart, and the app would otherwise write its files somewhere nothing
            // reads them, silently.
            guard url.standardizedFileURL.lastPathComponent == identity.appGroupIdentifier else {
                throw ResolutionError.groupContainerUnavailable
            }
            return url
        }

        // Not sandboxed into the group. `NSHomeDirectory()` is the real home here — inside a
        // sandbox it would be the container's `Data` directory, which is exactly why the call
        // above comes first.
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            .appending(
                path: "Library/Group Containers/\(identity.appGroupIdentifier)",
                directoryHint: .isDirectory
            )
    }
}
