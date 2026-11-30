import QotaFolioCore

/// Codex's sign-in, as the app makes it on the environment every sign-in is handed. The catalog that
/// `tools/gen` writes, `ProviderSignIns`, names it by its folder: `providers/codex/signin/` is `CodexSignIn`.
nonisolated enum CodexSignIn {
    /// A new sign-in flow, for one attempt: a device code, polled until the person approves it, and traded
    /// for tokens.
    static func flow(in environment: ProviderEnvironment) -> any OAuthTokenAcquirer {
        OpenAIOAuthAcquirer(
            transport: environment.transport,
            browser: environment.browser,
            clock: environment.clock,
            now: environment.now,
            log: environment.log
        )
    }

    /// Whose account a grant is. It costs nothing: the grant's own token says it.
    static func identity(in environment: ProviderEnvironment) -> any ProviderIdentityFetching {
        OpenAITokenIdentity()
    }

    /// How the vault refreshes a sign-in: a POST to the token address. ChatGPT names no revoke address, so a grant
    /// ends when the vault deletes it.
    static let refresh: any GrantRefreshing = OpenAIRefresh()
}
