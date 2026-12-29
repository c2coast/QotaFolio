import Foundation
import Kit

public nonisolated struct CredentialRevision: RawRepresentable, Codable, Hashable, Sendable { public let rawValue: UUID; public init(rawValue: UUID) { self.rawValue = rawValue } }

/// The name of an account's sign-in in the Keychain: `account/` and the account's id, a UUID in upper case, as every
/// version has written it. The launch's sweep deletes each item no account names, so a name in any other form would lose
/// a person's sign-in.
public nonisolated struct CredentialReference: Hashable, Sendable {
  public let rawValue: String

  /// A name read back from the Keychain, or written by hand in a test. Code that starts from an account takes one of the
  /// two below.
  public init(rawValue: String) { self.rawValue = rawValue }

  /// The name for an account whose id is this UUID: the one spelling of a name, and the way in for the code that makes a
  /// new account's id.
  public init(uuid: UUID) { rawValue = "account/\(uuid.uuidString)" }

  /// The name for an account by its id. It answers nil for an id of any form but a UUID in upper case, because an
  /// `AccountID` is text and holds any. A caller refuses what it was asked to do on nil. It never goes on with another name,
  /// which would point the sweep at a sign-in the vault never wrote, and never stops the app, which could then not update
  /// itself.
  public init?(accountID: AccountID) {
    guard let uuid = UUID(uuidString: accountID.rawValue), uuid.uuidString == accountID.rawValue else { return nil }
    self.init(uuid: uuid)
  }
}

/// Which provider account a grant belongs to.
///
/// Two QotaFolio accounts could be one provider account and nothing in the app could tell.
/// The authorize page grants whichever account the browser is already signed in to, and the
/// token response says nothing about whose account it is — so "Work" and "Personal" would
/// show identical bars under two names and the app would never say a word. This is what the
/// app asks the provider so it can say so.
///
/// **An account may not have one.** A row whose provider has not been asked carries no
/// identity, and neither does one whose provider could not answer. That is a normal
/// state: the account polls, shows its numbers and behaves in every way like any other. It
/// simply cannot take part in duplicate detection until the provider has been asked.
public nonisolated struct ProviderAccountIdentity: Equatable, Hashable, Sendable {
  /// The provider's own identifier for the account, as its sign-in reads it from the provider's
  /// answer or from the grant itself.
  public let accountKey: String

  /// The organization the grant acts within, when the provider names one. One account can hold
  /// several organizations with separate quotas, so this is part of the identity and not
  /// decoration.
  public let organizationKey: String?

  /// The address the provider prints for the account. Shown to the user when a second grant
  /// turns out to be the first account again; never used to decide identity, because a
  /// person can change their email and still be the same account.
  public let emailAddress: String?

  public init(accountKey: String, organizationKey: String?, emailAddress: String?) {
    self.accountKey = accountKey
    self.organizationKey = organizationKey
    self.emailAddress = emailAddress
  }

  /// Whether two grants are the same account acting in the same place.
  ///
  /// The email is deliberately not part of this. A different organization on the same
  /// account is a different set of numbers, so it is a legitimate second row.
  public func isSameAccount(as other: ProviderAccountIdentity) -> Bool {
    accountKey == other.accountKey && organizationKey == other.organizationKey
  }
}

public nonisolated enum AccountAuthorizationState: Equatable, Sendable { case connected; case needsReauthentication(failedRevision: CredentialRevision?) }

public nonisolated struct AccountConfig: Equatable, Sendable, Identifiable {
  public let id: AccountID; public var name: String; public let provider: AccountProvider; public let credentialReference: CredentialReference; public var displayOrder: Int; public var authorizationState: AccountAuthorizationState
  /// Which provider account this grant belongs to, once the provider has been asked. `nil`
  /// until then.
  public var providerIdentity: ProviderAccountIdentity?
  /// True when the sign-in changed and the provider could not say whose it is: `providerIdentity` is
  /// the earlier sign-in's, the history stays, and the provider is asked again. `Reconnect` sets it and
  /// clears it.
  public var identityInDoubt: Bool
  public init(id: AccountID, name: String, provider: AccountProvider, credentialReference: CredentialReference, displayOrder: Int, authorizationState: AccountAuthorizationState, providerIdentity: ProviderAccountIdentity? = nil, identityInDoubt: Bool = false) {
    self.id = id; self.name = name; self.provider = provider; self.credentialReference = credentialReference; self.displayOrder = displayOrder; self.authorizationState = authorizationState; self.providerIdentity = providerIdentity; self.identityInDoubt = identityInDoubt } }
