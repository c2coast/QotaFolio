import Foundation
import Kit
import Store

/// What the store says of the accounts, in the three states the app acts on, and only those.
///
/// The sweep of the Keychain deletes every sign-in that no account names, and it runs only on
/// `.loaded`. So a store that never held an account is `.missing`, never an empty list, and a store
/// that cannot say which accounts there are is `.unreadable`: a migration from 1.0.0 that failed or
/// did not finish, an account whose id or refused revision is not written as the app writes one, a store
/// that did not read or did not open. The app and `qota` read the store through this one rule.
public nonisolated enum StoredAccounts: Equatable, Sendable {
    /// The store never held an account.
    case missing
    /// The accounts the store holds, in the store's order. It may be empty: the person removed every
    /// account.
    case loaded([Account])
    /// The store cannot say which accounts there are, and why.
    case unreadable(String)

    public init(_ answer: Recorder.Accounts) {
        switch answer {
        case .neverHeld:
            self = .missing
        case .migrationUnsettled(let why):
            self = .unreadable(why)
        case .held(let accounts):
            if let foreign = accounts.lazy.compactMap(Self.foreignWord).first {
                self = .unreadable("the store holds an account id or a revision that is not a UUID in upper case: \(foreign)")
            } else {
                self = .loaded(accounts)
            }
        }
    }

    /// The door. An account's id, and the revision of its sign-in that was refused, must each be a UUID
    /// written as the app writes one, upper case. This answers the first that is not, and one such word
    /// refuses the whole list. The Keychain name of a sign-in is made from the id, so an account left
    /// out here, or carried on under an id that names nothing, would leave its sign-in named by no
    /// account, which the sweep deletes.
    private static func foreignWord(of account: Account) -> String? {
        let revision: String? = if case .needsSignIn(let revision) = account.status { revision } else { nil }
        return [account.id.rawValue, revision].compactMap(\.self).first { UUID(uuidString: $0)?.uuidString != $0 }
    }
}
