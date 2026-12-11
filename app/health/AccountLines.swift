import Foundation
import Kit

/// What the Health list needs to know of one account.
public nonisolated struct AccountFact: Equatable, Sendable {
    /// The name a person gave the account, which is the line's subject.
    public let name: String
    /// The provider's name as a person says it, such as `Anthropic`.
    public let provider: String
    public let signedIn: Bool
    /// The words of the provider's refusal of the refresh that ended the sign-in, when the app kept them.
    public let reason: String?

    public init(name: String, provider: String, signedIn: Bool, reason: String? = nil) {
        (self.name, self.provider, self.signedIn, self.reason) = (name, provider, signedIn, reason)
    }
}

/// The lines for the accounts: one for each account, signed in or needing its sign in, and one that asks for an
/// account when there is none.
public nonisolated enum AccountLines {
    public static func lines(_ accounts: [AccountFact]) -> [HealthLine] {
        guard !accounts.isEmpty else {
            return [HealthLine(
                part: .accounts, title: "Accounts", says: "No account is signed in.", state: .needsYou,
                step: .init(words: "Open QotaFolio from the menu bar and add an account.", action: .addAccount)
            )]
        }
        return accounts.map { account in
            guard !account.signedIn else {
                return HealthLine(part: .accounts, subject: account.name, title: "Account", says: "\(account.name) is signed in.", state: .ok)
            }
            let because = account.reason.map { ", because \(account.provider) refused to renew it and said \"\($0)\"" } ?? ""
            return HealthLine(
                part: .accounts, subject: account.name, title: "Account", says: "\(account.name) needs its sign in\(because).", state: .broken,
                step: .init(words: "Sign in to \(account.name) again from QotaFolio's panel.", action: .signIn)
            )
        }
    }
}
