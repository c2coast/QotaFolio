#if DEBUG
import Foundation
import Kit
import QotaFolioModel

/// A sign-in as it stands in the item store when the vault starts, for a Debug build that runs the
/// real vault with no real sign-in.
public nonisolated struct SeededSignIn: Sendable {
    public let account: AccountID
    public let revision: CredentialRevision
    public let receivedAt: Date
    public let provider: AccountProvider
    public let access: String
    public let refresh: String
    public let expiresAt: Date?
    /// The provider's own id for the account, for a provider whose grant carries one.
    public let providerAccount: String?

    public init(account: AccountID, revision: CredentialRevision, receivedAt: Date, provider: AccountProvider,
                access: String, refresh: String, expiresAt: Date?, providerAccount: String?) {
        (self.account, self.revision, self.receivedAt, self.provider) = (account, revision, receivedAt, provider)
        (self.access, self.refresh, self.expiresAt, self.providerAccount) = (access, refresh, expiresAt, providerAccount)
    }

    /// Why a seeded sign-in is not kept: its provider's grant could not hold it, or its account's id names no item.
    public struct Unfit: Error, CustomStringConvertible {
        public let description: String
    }
}

public extension InMemoryItemStore {
    /// The item store in memory, holding these sign-ins, each under its account's item and in the
    /// bytes the vault writes.
    convenience init(seeding signIns: [SeededSignIn]) throws {
        let items = try signIns.map { signIn in
            guard let envelope = StoredTokenEnvelope.whole(
                revision: signIn.revision, receivedAt: signIn.receivedAt, provider: signIn.provider,
                accessToken: SecretString(signIn.access), refreshToken: SecretString(signIn.refresh),
                expiresAt: signIn.expiresAt, account: signIn.providerAccount.map(SecretString.init)
            ) else {
                throw SeededSignIn.Unfit(description: "The sign-in of \(signIn.account.rawValue) is not one a \(signIn.provider.rawValue) grant holds.")
            }
            guard let reference = CredentialReference(accountID: signIn.account) else {
                throw SeededSignIn.Unfit(description: "The account id \(signIn.account.rawValue) names no sign-in: it is not a UUID in upper case.")
            }
            return (reference, try StoredTokenCoder.encode(envelope))
        }
        self.init(items: Dictionary(items, uniquingKeysWith: { _, last in last }))
    }
}
#endif
