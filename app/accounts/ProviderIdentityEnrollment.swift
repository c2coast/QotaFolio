import Foundation
import Kit

/// Answers the one question the add flow has to ask before it commits a grant: **is this
/// provider account already in the app?**
///
/// Called by the account lifecycle after a grant is minted and the provider asked whose it is, and
/// before the vault keeps it. A match is not an error the app recovers from — it is the
/// user having granted the same account twice, which the browser will do silently every
/// time it is already signed in.
///
/// It answers what follows for a grant that the app lets go, too: whether it may be a grant of an account in the list.
public nonisolated enum ProviderIdentityEnrollment {
  /// The account this identity collides with, or `nil` when it is new.
  ///
  /// - Parameters:
  ///   - identity: the identity the provider reported for the grant just made.
  ///   - provider: which provider it came from. Identifiers are only unique within one
  ///     provider, so a match is never claimed across providers.
  ///   - accounts: the rows the app already holds.
  ///   - excluding: an account that may not collide with itself — the row being
  ///     reconnected, in the flow that mints a fresh grant for an account already present.
  /// - Returns: the colliding account, so the caller can name it. An account whose identity
  ///   is not yet known never collides: the app has not asked the provider about it, and
  ///   refusing on a guess would block a legitimate second account.
  public static func existingAccount(
    matching identity: Account.ProviderIdentity,
    provider: Provider,
    in accounts: [Account],
    excluding excluded: AccountID? = nil
  ) -> Account? {
    accounts.first { account in
      guard account.provider == provider else { return false }
      guard account.id != excluded else { return false }
      return account.identity == identity
    }
  }

  /// Whether the grant of a new sign-in that is not kept may be a grant of an account in the list. The app ends a grant it
  /// lets go, this one or a removed account's below, at the provider only when the answer is no.
  ///
  /// The two mistakes do not cost the same. Nobody has seen whether the end of one grant at a provider ends the same
  /// account's others, and if it does, an account that works is signed out. A grant that is not ended harms nobody, because
  /// its tokens are gone from this Mac. So every doubt answers yes: the provider has not said whose the grant is, or an
  /// account of that provider has a sign-in whose identity is unknown or in doubt. The organization is left out, because
  /// two organizations of one provider account are two accounts of the list and one account at the provider.
  public static func mayBeListed(
    _ identity: Account.ProviderIdentity?,
    provider: Provider,
    in accounts: [Account]
  ) -> Bool {
    guard let identity else { return true }
    return accounts.contains { $0.provider == provider && mayBeOneAccount(identity, settledIdentity(of: $0)) }
  }

  /// Whether the grant of an account taken out of the list may be a grant of one that stays in it. The rule is the one above,
  /// but for a removed account whose identity is unknown or in doubt: its grant was the account's own, so with no account
  /// of its provider left it can be nobody else's, and the answer is no.
  public static func mayBeListed(removed: Account, in accounts: [Account]) -> Bool {
    accounts.contains { $0.provider == removed.provider && mayBeOneAccount(settledIdentity(of: removed), settledIdentity(of: $0)) }
  }

  /// Whether two identities at one provider may be one account there. One that is not known may be any.
  private static func mayBeOneAccount(_ one: Account.ProviderIdentity?, _ other: Account.ProviderIdentity?) -> Bool {
    guard let one, let other else { return true }
    return one.accountKey == other.accountKey
  }

  private static func settledIdentity(of account: Account) -> Account.ProviderIdentity? {
    account.identityInDoubt ? nil : account.identity
  }

  /// The accounts whose provider identity is still unknown or in doubt, in display order.
  ///
  /// A row whose provider was never asked starts here. It works normally; it simply cannot
  /// take part in the check above until the provider says whose account it is. A row
  /// whose sign-in changed while the provider could not say whose it is waits here too, so
  /// the answer can settle its history. This is the list the identity backfill walks.
  public static func awaitingIdentity(in accounts: [Account]) -> [Account] {
    accounts
      .filter { $0.identity == nil || $0.identityInDoubt }
      .sorted { $0.order < $1.order }
  }
}
