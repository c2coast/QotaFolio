import Foundation
import Kit

/// What Codex's sign-in sends that is not an address. Each address is the one `provider.json` names, read from
/// the catalog.
nonisolated enum OpenAIWire {
    static let provider = Provider.openai
    static let deviceStart = provider.address("deviceStart")!
    static let devicePoll = provider.address("devicePoll")!
    static let token = provider.address("token")!

    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    /// The page a person types the code on. The app opens it in the browser and never sends to it.
    static let verificationURL = "https://auth.openai.com/codex/device"
    static let exchangeRedirectURI = "https://auth.openai.com/deviceauth/callback"

    static let deviceDeadline: Duration = .seconds(900)
    /// How long the one asking after the deadline may take.
    static let lastAsking: Duration = .seconds(10)
    static let slowDownWidening: Duration = .seconds(5)
}
