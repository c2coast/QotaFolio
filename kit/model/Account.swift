import Foundation

/// One account as the app keeps it: which provider, the name a person gave it, its place in the
/// list, whether its sign-in works, which provider account the sign-in belongs to, and whether that
/// identity is in doubt. Every part of the app says an account with this one value.
///
/// The id is version 1.0.0's UUID, upper case, because the Keychain item of a sign-in is named
/// from it.
public struct Account: Hashable, Sendable, Identifiable {
    public let id: AccountID
    public let provider: Provider
    public var name: String
    /// Its place in the list, from 0.
    public var order: Int
    public var status: Status
    /// Which provider account the sign-in belongs to. Absent until the provider has been asked.
    public var identity: ProviderIdentity?
    /// The sign-in changed and the provider could not say whose it is, so `identity` is the earlier
    /// sign-in's and may not be this one's. The history stays, and the provider is asked again.
    /// `Reconnect` sets it and clears it.
    public var identityInDoubt: Bool

    public init(id: AccountID, provider: Provider, name: String, order: Int, status: Status, identity: ProviderIdentity?,
                identityInDoubt: Bool = false) {
        (self.id, self.provider, self.name, self.order, self.status, self.identity) = (id, provider, name, order, status, identity)
        self.identityInDoubt = identityInDoubt
    }

    public enum Status: Hashable, Sendable {
        case connected
        /// The sign-in was refused. The revision is the sign-in that failed, when it is known: a UUID as
        /// the store holds it, in upper case. It is compared with a sign-in's as the vault's
        /// `CredentialRevision`, never as text.
        case needsSignIn(failedRevision: String?)
    }

    /// Which provider account a sign-in belongs to.
    ///
    /// Two accounts of the list could be one provider account and nothing in the app could tell. The
    /// authorize page grants whichever account the browser is already signed in to, and the token
    /// response says nothing about whose account it is, so "Work" and "Personal" would show the same
    /// numbers under two names and the app would never say a word. This is what the app asks the
    /// provider so it can say so.
    ///
    /// **An account may not have one.** An account whose provider has not been asked has no identity,
    /// and neither does one whose provider could not answer. That is a normal state: the account is
    /// polled, shows its numbers and behaves in every way like any other. It cannot take part in
    /// finding a duplicate until the provider has said whose it is.
    public struct ProviderIdentity: Hashable, Sendable {
        /// The provider's own identifier for the account, as its sign-in reads it from the provider's
        /// answer or from the grant itself.
        public let accountKey: String
        /// The organization the grant acts within, when the provider names one. One account can hold
        /// several organizations with separate quotas, so this is part of the identity.
        public let organizationKey: String?
        /// The address the provider prints for the account. It never decides the identity.
        public let emailAddress: String?

        public init(accountKey: String, organizationKey: String?, emailAddress: String?) {
            (self.accountKey, self.organizationKey, self.emailAddress) = (accountKey, organizationKey, emailAddress)
        }

        /// Whether two grants are the same account acting in the same place.
        ///
        /// The email is left out on purpose: a person can change it and still be the same account. A
        /// different organization on the same account is a different set of numbers, so it is a second
        /// account of the list.
        public func isSameAccount(as other: ProviderIdentity) -> Bool {
            accountKey == other.accountKey && organizationKey == other.organizationKey
        }
    }
}
