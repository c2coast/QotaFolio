import Foundation
import Kit

/// The reconnect rule: what the identity of an account's sign-in says of the history the account holds.
///
/// The two mistakes do not cost the same. Forgetting weeks of an account's history because one request
/// for its profile failed is a large loss that nobody sees. Joining two accounts' histories takes a
/// deliberate sign-in to another account, and a later answer of the provider still catches it. So the
/// history goes only when both identities are known and name two accounts. "The same account" is
/// `isSameAccount`: the same account key and the same organization key, the email ignored.
///
/// A reconnect never comes to a forgetting. `SignInIdentities` asks this rule before the new sign-in is kept, and refuses
/// one that is another account's, so the account stays as it is. A forgetting is left to a later answer about an account in
/// doubt.
///
/// The rule runs where a sign-in's identity becomes known: at an add and a reconnect, with the answer
/// the provider gave or with none, at the launch repair of a sign-in that landed and was not recorded,
/// with none, and at the identity backfill, which asks again. It ends in the same place however often it
/// runs: once the row carries the sign-in's identity, the same answer again keeps everything.
public nonisolated enum Reconnect: Equatable, Sendable {
    /// The history stays, and the row carries the sign-in's identity, not in doubt.
    case keep
    /// The history is another account's. It is forgotten, and the row carries the sign-in's identity.
    case forget
    /// It cannot be told. The history and the row's identity stay, and the identity is in doubt until
    /// the provider answers for the sign-in.
    case doubt

    /// - Parameters:
    ///   - kept: the identity the row holds, the earlier sign-in's.
    ///   - signedIn: the identity the provider gave for the row's sign-in, or nil when it did not answer.
    public init(kept: Account.ProviderIdentity?, signedIn: Account.ProviderIdentity?) {
        switch (kept, signedIn) {
        case (nil, _):
            // The earlier sign-in never said whose it was, and it is gone, so nothing can ever be compared.
            self = .keep
        case (.some, nil):
            self = .doubt
        case (.some(let kept), .some(let signedIn)):
            self = kept.isSameAccount(as: signedIn) ? .keep : .forget
        }
    }
}

@MainActor extension Reconnect {
    /// Applies the rule to one account of the list: its row takes what the verdict says, and its history
    /// is forgotten when the verdict is `.forget`. An account the list no longer holds is left alone.
    ///
    /// A forgetting is three writes, each kept before the next: the row in doubt, the history gone, then
    /// the new identity with the doubt cleared. A crash after any of them leaves a row in doubt or a
    /// finished forgetting, and the launch asks a row in doubt again, so the rule ends where it would
    /// have. The forgetting takes its place among the store's writes at the call, before the caller
    /// resets the polling's lineage, so no reading of the new sign-in goes in ahead of it.
    @discardableResult
    public static func settle(_ id: AccountID, signedIn: Account.ProviderIdentity?,
                              catalog: any AccountCataloging, store: any AccountsStoring) -> Reconnect? {
        guard let row = catalog.accounts.first(where: { $0.id == id }) else { return nil }
        let verdict = Reconnect(kept: row.identity, signedIn: signedIn)
        switch verdict {
        case .keep:
            catalog.recordProviderIdentity(signedIn, inDoubt: false, for: id)
        case .forget:
            let kept = row.identity
            catalog.recordProviderIdentity(kept, inDoubt: true, for: id)
            store.forgetHistory(id, after: { await catalog.drainPendingCommits() }) {
                // A later sign-in that changed the row meanwhile has settled it by the rule itself.
                guard let now = catalog.accounts.first(where: { $0.id == id }),
                      now.identity == kept, now.identityInDoubt else { return }
                catalog.recordProviderIdentity(signedIn, inDoubt: false, for: id)
            }
        case .doubt:
            catalog.recordProviderIdentity(row.identity, inDoubt: true, for: id)
        }
        return verdict
    }
}
