import Foundation
import QotaFolioModel

public nonisolated protocol CredentialItemStore: Sendable {
    func read(_ reference: CredentialReference) throws -> Data?
    func upsert(_ data: Data, for reference: CredentialReference) throws
    func delete(_ reference: CredentialReference) throws
    /// Removes **every** item this app owns, in one call. Not the first one. Not one per call
    /// until the store says it is empty.
    ///
    /// It is a requirement of the protocol and not a convenience on one implementation for two
    /// reasons, and both of them are about what a caller must be able to promise a user.
    ///
    /// A caller must be able to wipe the store **without first enumerating it**. An item this
    /// app cannot list, read or decode — a locked keychain, an envelope from a schema this
    /// build has never seen — still has to go, and it cannot go if the wipe is a loop over
    /// whatever the reading half managed to find.
    ///
    /// And its correctness cannot be seen in a one-item test. See
    /// `KeychainTokenStore.deleteAllOwnedItems()` for the platform behaviour that makes that
    /// true, which is measured rather than assumed.
    ///
    /// Removing nothing is a success: there was nothing to remove.
    func deleteAllOwnedItems() throws
    func enumerateReferences() throws -> Set<CredentialReference>
}

/// What an item store throws when it cannot answer. `.unavailable` is the locked Keychain: the item
/// may well be there, so a caller never reads it as absent.
nonisolated enum KeychainError: Error, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    case unavailable
    case unexpected(OSStatus)
    case malformedResult

    var description: String {
        switch self {
        case .unavailable:
            "keychain unavailable"
        case .unexpected(let status):
            "keychain operation failed with status \(status)"
        case .malformedResult:
            "keychain returned malformed attributes"
        }
    }

    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: []) }
}
