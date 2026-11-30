import Foundation
import Kit
import QotaFolioCore
import Testing

/// The usage request each provider's account sends is the request version 1.4.0 sent, header for header.
/// 1.4.0's two usage clients built each request by hand; every expected value here was worked from their
/// code, `AnthropicUsageRequestCore.makeRequest` and `OpenAIUsageRequestCore.makeRequest`, for the app at
/// 1.4.0, before they were deleted. The owner's accounts are polled by this request, and a wrong header
/// would stop his readings.
@Suite("The usage request")
struct RequestTests {
    /// What 1.4.0 sent, as it reached the transport.
    struct Wanted: Sendable, CustomTestStringConvertible {
        let account: QotaFolioModel.AccountID
        let trigger: PollTrigger
        let url: String
        let headers: [String: String]
        /// Whether the poll may go out over a constrained or an expensive network: only when somebody
        /// is waiting for it.
        let spends: Bool

        var testDescription: String { "\(url), \(trigger)" }
    }

    static let claude: [String: String] = [
        "Accept": "application/json",
        "anthropic-beta": "oauth-2025-04-20",
        "User-Agent": "QotaFolio/1.4.0 (macOS)",
        "x-client-app": "QotaFolio/1.4.0",
        "Authorization": "Bearer claude-access-1",
    ]

    static let codex: [String: String] = [
        "Authorization": "Bearer codex-access-1",
        "ChatGPT-Account-Id": "codex-workspace-1",
        "Accept": "application/json",
    ]

    static let cases = [
        Wanted(account: Polls.claude, trigger: .scheduled, url: "https://api.anthropic.com/api/oauth/usage", headers: claude, spends: false),
        Wanted(account: Polls.claude, trigger: .panelOpened, url: "https://api.anthropic.com/api/oauth/usage", headers: claude, spends: true),
        Wanted(account: Polls.codex, trigger: .contextChanged, url: "https://chatgpt.com/backend-api/wham/usage", headers: codex, spends: false),
        Wanted(account: Polls.codex, trigger: .manual, url: "https://chatgpt.com/backend-api/wham/usage", headers: codex, spends: true),
    ]

    @Test("Each provider's account asks as 1.4.0 asked", arguments: cases)
    @MainActor
    func asks(_ wanted: Wanted) async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)], .openAIUsage: [.init(200, Answers.codex)]])
        let (engine, desk) = try await Polls.engine(servers)
        await engine.poll(wanted.account, trigger: wanted.trigger, manualCycle: nil)
        _ = try await desk.answered()

        // The guard admitted it, since it reached the servers, and nothing else was sent.
        let sent = try #require(servers.sent.only)
        let request = sent.request
        #expect(request.url?.absoluteString == wanted.url)
        #expect(request.httpMethod == "GET")
        #expect(request.allHTTPHeaderFields == wanted.headers)
        #expect(request.httpBody == nil)
        #expect(request.allowsConstrainedNetworkAccess == wanted.spends)
        #expect(request.allowsExpensiveNetworkAccess == wanted.spends)
        // 1.4.0 set no time limit of its own, so the request carried URLRequest's sixty seconds.
        #expect(request.timeoutInterval == 60)
        #expect(sent.mostBytes == 262_144)
    }

    @Test("A sign-in of the other provider sends nothing, so one provider's token never reaches the other's server")
    func anotherProvidersToken() {
        let codexToken = ValidAccessToken(provider: .openai, accessToken: SecretString("codex-access-1"),
                                          account: SecretString("codex-workspace-1"), revision: Polls.revision)
        let claudeToken = ValidAccessToken(provider: .anthropic, accessToken: SecretString("claude-access-1"),
                                           account: nil, revision: Polls.revision)
        let (claude, codex) = (ProviderParts.of(.anthropic).usage, ProviderParts.of(.openai).usage)
        #expect(URLRequest(usage: claude, of: .anthropic, token: codexToken, appVersion: "1.4.0", for: .manual) == nil)
        #expect(URLRequest(usage: codex, of: .openai, token: claudeToken, appVersion: "1.4.0", for: .manual) == nil)
        // A version no header can carry, as 1.4.0 refused it.
        #expect(URLRequest(usage: claude, of: .anthropic, token: claudeToken, appVersion: "1.4 beta", for: .manual) == nil)
        #expect(URLRequest(usage: claude, of: .anthropic, token: claudeToken, appVersion: "1.4.0", for: .manual) != nil)
    }
}

/// Answers each provider reads, worked by hand: Claude's session at 12 percent until Mon 15:00 UTC and
/// its week at 58 until Fri 13:00; Codex's Plus session at 12 percent and its week at 40.
enum Answers {
    static let claude = #"""
        {"five_hour":null,"limits":[
          {"kind":"session","group":"session","percent":12,"resets_at":"2026-11-30T15:00:00Z","severity":"normal"},
          {"kind":"weekly_all","group":"weekly","percent":58,"resets_at":"2026-12-04T13:00:00Z","severity":"normal"}]}
        """#

    static let codex = #"""
        {"plan_type":"plus","rate_limit":{
          "primary_window":{"used_percent":12,"limit_window_seconds":18000,"reset_at":1796050800},
          "secondary_window":{"used_percent":40,"limit_window_seconds":604800,"reset_at":1796389200}}}
        """#
}

extension Array {
    /// The one element of an array that holds exactly one.
    var only: Element? { count == 1 ? first : nil }
}
