import Foundation

/// One account as the app keeps it: which provider, the name a person gave it, its place in the
/// list, whether its sign-in works, which provider account the sign-in belongs to, and whether that
/// identity is in doubt.
///
/// The id is version 1.0.0's UUID, upper case, because the Keychain item of a sign-in is named
/// from it.
public struct Account: Hashable, Sendable {
    public let id: AccountID
    public let provider: Provider
    public let name: String
    /// Its place in the list, from 0.
    public let order: Int
    public let status: Status
    /// Absent until the provider has been asked whose account it is.
    public let identity: ProviderIdentity?
    /// The sign-in changed and the provider could not say whose it is, so `identity` is the earlier
    /// sign-in's and may not be this one's. The provider is asked again.
    public let identityInDoubt: Bool

    public init(id: AccountID, provider: Provider, name: String, order: Int, status: Status, identity: ProviderIdentity?,
                identityInDoubt: Bool = false) {
        (self.id, self.provider, self.name, self.order, self.status, self.identity) = (id, provider, name, order, status, identity)
        self.identityInDoubt = identityInDoubt
    }

    /// Each raw value is the word version 1.0.0 wrote, and the Recorder keeps.
    public enum Provider: String, Hashable, Sendable, CaseIterable {
        case anthropic, openai
    }

    public enum Status: Hashable, Sendable {
        case connected
        /// The sign-in was refused. The revision is the sign-in that failed, when it is known.
        case needsSignIn(failedRevision: String?)
    }

    /// The provider's own name for the account a sign-in belongs to.
    public struct ProviderIdentity: Hashable, Sendable {
        public let accountKey: String
        public let organizationKey: String?
        public let emailAddress: String?

        public init(accountKey: String, organizationKey: String?, emailAddress: String?) {
            (self.accountKey, self.organizationKey, self.emailAddress) = (accountKey, organizationKey, emailAddress)
        }
    }
}
