import Foundation
import QotaFolioCore

/// Each provider's sign-in flow, and the answer to "whose account is this grant?", on the environment
/// every sign-in is handed. The one place the app names a provider's sign-in parts. Its usage request
/// and its parser are named in `app/providers/Parts.swift`, which the tools compile too; these compile
/// into this framework alone. A catalog generated from `providers/*/` replaces both in a later piece.
public nonisolated enum ProviderSignIns {
  /// A new sign-in flow of the provider, for one attempt.
  public static func flow(
    for provider: AccountProvider,
    in environment: ProviderEnvironment
  ) -> any OAuthTokenAcquirer {
    switch provider {
    case .anthropic:
      AnthropicOAuthAcquirer(
        transport: environment.transport,
        makeListener: { AnthropicLoopbackListener() },
        browser: environment.browser,
        random: environment.random,
        clock: environment.clock,
        now: environment.now,
        log: environment.log
      )
    case .openai:
      OpenAIOAuthAcquirer(
        transport: environment.transport,
        browser: environment.browser,
        clock: environment.clock,
        now: environment.now,
        log: environment.log
      )
    }
  }

  /// Whose account a grant is. Anthropic costs a GET to `/api/oauth/profile`; ChatGPT costs nothing,
  /// because its grant already carries the answer.
  public static func identity(
    for provider: AccountProvider,
    in environment: ProviderEnvironment
  ) -> any ProviderIdentityFetching {
    switch provider {
    case .anthropic:
      AnthropicProfileClient(
        transport: environment.transport,
        appVersion: environment.appVersion,
        now: environment.now,
        clock: environment.clock,
        log: environment.log
      )
    case .openai:
      OpenAITokenIdentity()
    }
  }
}
