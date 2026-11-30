import Foundation

public nonisolated enum OpenAIWire {
    public static let authHost: StaticString = "auth.openai.com"
    public static let deviceUsercodePath: StaticString = "/api/accounts/deviceauth/usercode"
    public static let devicePollPath: StaticString = "/api/accounts/deviceauth/token"
    public static let tokenPath: StaticString = "/oauth/token"

    public static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    public static let deviceUsercodeURL = "https://auth.openai.com/api/accounts/deviceauth/usercode"
    public static let verificationURL = "https://auth.openai.com/codex/device"
    public static let devicePollURL = "https://auth.openai.com/api/accounts/deviceauth/token"
    public static let tokenURL = "https://auth.openai.com/oauth/token"
    public static let exchangeRedirectURI = "https://auth.openai.com/deviceauth/callback"
    public static let claimNamespace = "https://api.openai.com/auth"
    public static let accountIDClaim = "chatgpt_account_id"

    public static let deviceDeadline: Duration = .seconds(900)
    public static let slowDownWidening: Duration = .seconds(5)
}
