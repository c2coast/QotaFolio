import Foundation
import Kit

/// What the Health list needs to know of one account.
public nonisolated struct AccountFact: Equatable, Sendable {
    /// The account's own id, which names its line and the account its Sign In step acts on: names are not unique.
    public let id: AccountID
    /// The name a person gave the account, which the line's words say.
    public let name: String
    /// The provider's name as a person says it, such as `Anthropic`.
    public let provider: String
    public let signedIn: Bool
    /// The words of the provider's refusal of the refresh that ended the sign-in, when the app kept them.
    public let reason: String?

    public init(id: AccountID, name: String, provider: String, signedIn: Bool, reason: String? = nil) {
        (self.id, self.name, self.provider, self.signedIn, self.reason) = (id, name, provider, signedIn, reason)
    }
}

/// The lines for the accounts: one for each account, signed in or needing sign-in, and one that asks for an account
/// when there is none.
public nonisolated enum AccountLines {
    public static func lines(_ accounts: [AccountFact]) -> [HealthLine] {
        guard !accounts.isEmpty else {
            return [HealthLine(
                part: .accounts, title: "Accounts", says: "No account is signed in.", state: .needsYou,
                step: .init(.addAccount)
            )]
        }
        return accounts.map { account in
            let subject = HealthLine.Subject(account: account.id, name: account.name)
            guard !account.signedIn else {
                return HealthLine(part: .accounts, subject: subject, title: "Account", says: "\(account.name) is signed in.", state: .ok)
            }
            let said = account.reason.map { " \(account.provider) would not renew it and said: \(quoted($0))" } ?? ""
            return HealthLine(
                part: .accounts, subject: subject, title: "Account", says: "\(account.name) needs sign-in.\(said)", state: .broken,
                step: .init(.signIn)
            )
        }
    }
}
