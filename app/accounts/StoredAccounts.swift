import Foundation
import Kit
import QotaFolioModel
import Store

/// What the store says of the accounts, in the three states the app acts on, and only those.
///
/// The sweep of the Keychain deletes every sign-in that no account names, and it runs only on
/// `.loaded`. So a store that never held an account is `.missing`, never an empty list, and a store
/// that cannot say which accounts there are is `.unreadable`: a migration from 1.0.0 that failed or
/// did not finish, an account the app cannot read back whole, a store that did not read or did not
/// open. The app and `qota` read the store through this one rule.
public nonisolated enum StoredAccounts: Equatable, Sendable {
    /// The store never held an account.
    case missing
    /// The accounts the store holds, each as the app keeps it, in the store's order. It may be empty:
    /// the person removed every account.
    case loaded([AccountConfig])
    /// The store cannot say which accounts there are, and why.
    case unreadable(String)

    public init(_ answer: Recorder.Accounts) {
        switch answer {
        case .neverHeld:
            self = .missing
        case .migrationUnsettled(let why):
            self = .unreadable(why)
        case .held(let accounts):
            do {
                self = .loaded(try accounts.map(AccountConfig.init(kept:)))
            } catch {
                self = .unreadable(String(describing: error))
            }
        }
    }

    public struct Refused: Error, CustomStringConvertible {
        public let description: String
    }
}

public nonisolated extension AccountConfig {
    /// An account read back from the store.
    ///
    /// Its id must be a UUID written as the app writes one, upper case, or it is refused, and with it
    /// the whole list: the Keychain name of a sign-in is made from the id, and an account left out here
    /// would leave its sign-in named by no account, which the sweep deletes. The same holds for the
    /// revision of a sign-in that was refused.
    init(kept account: Kit.Account) throws {
        _ = try Self.uuid(account.id.rawValue)
        guard let reference = CredentialReference(accountID: account.id) else {
            throw StoredAccounts.Refused(description: "the store holds an account id that names no sign-in: \(account.id.rawValue)")
        }
        let state: AccountAuthorizationState = switch account.status {
        case .connected: .connected
        case .needsSignIn(let revision): .needsReauthentication(failedRevision: try revision.map { CredentialRevision(rawValue: try Self.uuid($0)) })
        }
        self.init(
            id: account.id, name: account.name, provider: account.provider.app, credentialReference: reference,
            displayOrder: account.order, authorizationState: state,
            providerIdentity: account.identity.map {
                ProviderAccountIdentity(accountKey: $0.accountKey, organizationKey: $0.organizationKey, emailAddress: $0.emailAddress)
            },
            identityInDoubt: account.identityInDoubt)
    }

    private static func uuid(_ text: String) throws -> UUID {
        guard let uuid = UUID(uuidString: text), uuid.uuidString == text else {
            throw StoredAccounts.Refused(description: "the store holds an account id or a revision that is not a UUID in upper case: \(text)")
        }
        return uuid
    }
}

public nonisolated extension Kit.Account {
    /// An account as the store keeps it. The id and a refused revision are the UUIDs' upper-case
    /// strings, as 1.0.0 wrote them and as the Keychain names a sign-in.
    init(_ config: AccountConfig) {
        let status: Status = switch config.authorizationState {
        case .connected: .connected
        case .needsReauthentication(let revision): .needsSignIn(failedRevision: revision?.rawValue.uuidString)
        }
        self.init(
            id: config.id, provider: Provider(config.provider), name: config.name, order: config.displayOrder,
            status: status,
            identity: config.providerIdentity.map {
                ProviderIdentity(accountKey: $0.accountKey, organizationKey: $0.organizationKey, emailAddress: $0.emailAddress)
            },
            identityInDoubt: config.identityInDoubt)
    }
}

nonisolated extension Kit.Provider {
    /// The provider the old tree's word names. `tools/gen` writes `AccountProvider` and `Provider.all` from
    /// the same folders, so every case names one.
    init(_ provider: AccountProvider) {
        guard let known = Self(rawValue: provider.rawValue) else {
            preconditionFailure("\(provider.rawValue) is no provider: run tools/gen, which writes both from the same folders.")
        }
        self = known
    }

    /// The old tree's word for the provider.
    var app: AccountProvider {
        guard let word = AccountProvider(rawValue: rawValue) else {
            preconditionFailure("\(rawValue) is no AccountProvider: run tools/gen, which writes both from the same folders.")
        }
        return word
    }
}
