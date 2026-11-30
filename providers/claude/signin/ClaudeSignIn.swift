import QotaFolioCore

/// Claude's sign-in, as the app makes it on the environment every sign-in is handed. The catalog that
/// `tools/gen` writes, `ProviderSignIns`, names it by its folder: `providers/claude/signin/` is `ClaudeSignIn`.
nonisolated enum ClaudeSignIn {
    /// A new sign-in flow, for one attempt: the provider's page in the browser, its answer on a loopback
    /// listener, and the code traded for tokens.
    static func flow(in environment: ProviderEnvironment) -> any OAuthTokenAcquirer {
        AnthropicOAuthAcquirer(
            transport: environment.transport,
            makeListener: { AnthropicLoopbackListener() },
            browser: environment.browser,
            random: environment.random,
            clock: environment.clock,
            now: environment.now,
            log: environment.log
        )
    }

    /// Whose account a grant is: a GET to the profile address.
    static func identity(in environment: ProviderEnvironment) -> any ProviderIdentityFetching {
        AnthropicProfileClient(
            transport: environment.transport,
            appVersion: environment.appVersion,
            now: environment.now,
            clock: environment.clock,
            log: environment.log
        )
    }

    /// How the vault refreshes a sign-in: a POST to the token address.
    static let refresh: any GrantRefreshing = AnthropicRefresh()

    /// How a grant ends at Anthropic: a POST of the refresh token to the revoke address.
    static func revoke(in environment: ProviderEnvironment) -> any GrantRevoking {
        AnthropicRevokeClient(transport: environment.transport, clock: environment.clock, log: environment.log)
    }
}
