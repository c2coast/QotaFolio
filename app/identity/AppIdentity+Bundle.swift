import Foundation
import Kit

/// The identity of the process that runs. Kit's `AppIdentity` derives the names from an identifier it is handed. This
/// reads the identifier from a bundle, and ends a process that has none. The app's framework and `qota` both compile it.
extension AppIdentity {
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
}
