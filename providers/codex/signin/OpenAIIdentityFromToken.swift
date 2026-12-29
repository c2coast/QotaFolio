import Foundation
import Kit
import QotaFolioModel

/// Answers whose ChatGPT account a grant is, from the grant itself.
///
/// ChatGPT needs no profile request: the `chatgpt_account_id` claim in the ID token already
/// names the account, and the vault has been carrying it since the grant was minted. So this
/// answers the question every provider's sign-in answers, and makes no request at all: the add
/// flow asks every provider the same question in the same line, and only some answers cost a
/// round trip.
public nonisolated struct OpenAITokenIdentity: ProviderIdentityFetching {
  public let provider: Provider = .openai

  public init() {}

  public func fetchIdentity(token: ValidAccessToken) async throws -> ProviderAccountIdentity {
    guard token.provider == provider, let accountID = token.account else {
      throw UsageProviderError.configuration
    }
    guard let identity = OpenAIAccountIdentity.make(chatGPTAccountID: accountID) else {
      throw UsageProviderError.invalidPayload
    }
    return identity
  }
}
