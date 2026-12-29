#if DEBUG
import CryptoKit
import Foundation
import Kit
import QotaFolioModel

/// A lane: an identity of its own for proving the app, the release's identifier, `.dev.`, and a name
/// of lower-case letters and digits, such as `net.c2coast.QotaFolio.dev.verify`. A Debug build under a
/// lane runs the stage and nothing else, so it never builds the wiring that reaches the network and
/// the login Keychain. A developer's own build, `.dev`, is no lane.
public nonisolated enum Lane {
    /// The lane's name, or none when the identifier is no lane.
    public static func name(of bundleID: String) -> String? {
        let prefix = AppIdentity.productionBundleID + ".dev."
        guard bundleID.hasPrefix(prefix) else { return nil }
        let name = bundleID.dropFirst(prefix.count)
        return name.wholeMatch(of: /[a-z0-9]+/) == nil ? nil : String(name)
    }
}

/// The ids the stage gives a recording's accounts. A recording holds no id, because the repository is
/// public and an id is the shape of the owner's own, so each id is made from the recording's name and
/// the account's: the same every launch, and another for every recording.
public nonisolated enum StageAccount {
    public static func id(recording: String, account: String) -> AccountID {
        AccountID(uuid("\(recording)/\(account)").uuidString)
    }

    /// The revision of the account's sign-in as the recording seeds it.
    public static func revision(recording: String, account: String) -> CredentialRevision {
        CredentialRevision(rawValue: uuid("\(recording)/\(account)/sign-in"))
    }

    /// A UUID of version 8, the one RFC 9562 leaves to the maker, from the SHA-256 of the name.
    private static func uuid(_ name: String) -> UUID {
        var bytes = Array(SHA256.hash(data: Data("qotafolio stage \(name)".utf8)).prefix(16))
        bytes[6] = 0x80 | (bytes[6] & 0x0F)
        bytes[8] = 0x80 | (bytes[8] & 0x3F)
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
#endif
