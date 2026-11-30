import Kit

extension Claude {
    /// The usage request: `GET https://api.anthropic.com/api/oauth/usage`, with the account's OAuth token.
    ///
    /// `anthropic-beta: oauth-2025-04-20` is what lets an OAuth token, and not an API key, call the API.
    /// `x-client-app` is Anthropic's own header for a client to name itself, in `name/version` shape.
    /// QotaFolio says who it is in it and in the User-Agent, and does not pretend to be Claude Code: the
    /// usage address does not gate on the User-Agent, so the pretence would buy nothing and cost the truth.
    /// An answer is about 2.5 KB; 256 KB is room for any answer and no more.
    public static let usage = UsageRequest(
        host: "api.anthropic.com",
        path: "/api/oauth/usage",
        headers: [
            .init("Accept", "application/json"),
            .init("anthropic-beta", "oauth-2025-04-20"),
            .init("User-Agent", .app, " (macOS)"),
            .init("x-client-app", .app),
        ],
        mostBytes: 256 * 1024
    )
}
