import Kit

extension Codex {
    /// The usage request: `GET https://chatgpt.com/backend-api/wham/usage`, the address the Codex CLI asks,
    /// with the account's OAuth token.
    ///
    /// `ChatGPT-Account-Id` names the ChatGPT account whose limits are asked: the one the sign-in was made
    /// for, which the sign-in carries, as the Codex CLI names it.
    public static let usage = UsageRequest(
        host: "chatgpt.com",
        path: "/backend-api/wham/usage",
        headers: [
            .init("ChatGPT-Account-Id", .signInAccount),
            .init("Accept", "application/json"),
        ],
        mostBytes: 256 * 1024
    )
}
