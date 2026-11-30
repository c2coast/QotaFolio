#if DEBUG
import Foundation
import QotaFolioCore

/// A sign-in as it stands in the item store when the vault starts, for a Debug build that runs the
/// real vault with no real sign-in.
public nonisolated struct SeededSignIn: Sendable {
    public enum Tokens: Sendable {
        case anthropic(access: String, refresh: String, expiresAt: Date)
        case openai(access: String, refresh: String, account: String, expiresAt: Date?)
    }

    public let account: AccountID
    public let revision: CredentialRevision
    public let receivedAt: Date
    public let tokens: Tokens

    public init(account: AccountID, revision: CredentialRevision, receivedAt: Date, tokens: Tokens) {
        (self.account, self.revision, self.receivedAt, self.tokens) = (account, revision, receivedAt, tokens)
    }
}

public extension InMemoryItemStore {
    /// The item store in memory, holding these sign-ins, each under its account's item and in the
    /// bytes the vault writes.
    convenience init(seeding signIns: [SeededSignIn]) throws {
        let items = try signIns.map { signIn in
            let payload: StoredTokenEnvelope.Payload = switch signIn.tokens {
            case .anthropic(let access, let refresh, let expiresAt):
                .anthropic(accessToken: SecretString(access), refreshToken: SecretString(refresh), expiresAt: expiresAt)
            case .openai(let access, let refresh, let account, let expiresAt):
                .openai(accessToken: SecretString(access), refreshToken: SecretString(refresh),
                        chatGPTAccountID: SecretString(account), accessExpiresAt: expiresAt)
            }
            let provider: AccountProvider = switch signIn.tokens {
            case .anthropic: .anthropic
            case .openai: .openai
            }
            let envelope = StoredTokenEnvelope(revision: signIn.revision, receivedAt: signIn.receivedAt, provider: provider, payload: payload)
            return (CredentialReference(accountID: signIn.account), try StoredTokenCoder.encode(envelope))
        }
        self.init(items: Dictionary(items, uniquingKeysWith: { _, last in last }))
    }
}
#endif
