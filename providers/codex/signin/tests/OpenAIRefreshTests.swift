import Foundation
import QotaFolioCore
@testable import QotaFolioKit
import Testing

/// Codex's refresh request and the reading of its answer. Every expected value is worked by hand: a form body that
/// keeps letters, digits and `-._~`, sends a space as `+` and every other byte escaped, and an answer that may leave
/// out the refresh token and the ID token.
@Suite("Codex's refresh")
struct OpenAIRefreshTests {
    static let moment = Date(timeIntervalSinceReferenceDate: 817_732_800)

    @Test("The request is a form POST to the token address with the refresh token")
    func request() {
        let request = OpenAIRefresh().request(refreshing: SecretString("re fresh*~1"))
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://auth.openai.com/oauth/token")
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json", "Content-Type": "application/x-www-form-urlencoded"])
        #expect(request.httpBody.map { String(decoding: $0, as: UTF8.self) }
            == "grant_type=refresh_token&client_id=app_EMoamEEZ73f0CkXaXp7hrann&refresh_token=re+fresh%2A~1")
    }

    @Test("An answer with only an access token leaves the refresh token, the account and the expiry unsaid")
    func answer() throws {
        let delta = try OpenAIRefresh().read(status: 200, body: Data(#"{"access_token":"access-2"}"#.utf8), receivedAt: Self.moment)
        #expect(delta.refreshToken == nil && delta.account == nil && delta.expiresAt == nil)
    }

    @Test("Four codes refuse the sign-in, and any other refusal is one to try again")
    func refusals() {
        let refresh = OpenAIRefresh()
        for code in ["invalid_grant", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused"] {
            #expect(throws: TokenRefreshError.permanent(OAuthRefusal(error: code, description: nil))) {
                try refresh.read(status: 401, body: Data(#"{"error":"\#(code)"}"#.utf8), receivedAt: Self.moment)
            }
        }
        #expect(throws: TokenRefreshError.transient(OAuthRefusal(error: "server_busy", description: nil))) {
            try refresh.read(status: 400, body: Data(#"{"error":"server_busy"}"#.utf8), receivedAt: Self.moment)
        }
    }

    /// OpenAI's refusal of a refresh token that was used already, in its API's envelope, as Codex's own test of its
    /// reader holds it (openai/codex, `codex-rs/login/src/auth/util.rs`). Codex's refresh tests answer the same
    /// envelope with 401.
    static let reused = """
        {
          "error": {
            "message": "Your refresh token has already been used to generate a new access token. Please try signing in again.",
            "type": "invalid_request_error",
            "param": null,
            "code": "refresh_token_reused"
          }
        }
        """

    @Test("A refusal in OpenAI's envelope refuses the sign-in by its code, with its message as the description")
    func envelope() {
        let refused = OAuthRefusal(
            error: "refresh_token_reused",
            description: "Your refresh token has already been used to generate a new access token. Please try signing in again."
        )
        #expect(throws: TokenRefreshError.permanent(refused)) {
            try OpenAIRefresh().read(status: 401, body: Data(Self.reused.utf8), receivedAt: Self.moment)
        }
    }

    @Test("An envelope with no message refuses by its code alone, and one with no code is one to try again")
    func envelopeParts() {
        #expect(throws: TokenRefreshError.permanent(OAuthRefusal(error: "refresh_token_expired", description: nil))) {
            try OpenAIRefresh().read(status: 401, body: Data(#"{"error":{"code":"refresh_token_expired"}}"#.utf8), receivedAt: Self.moment)
        }
        #expect(throws: TokenRefreshError.transient(nil)) {
            try OpenAIRefresh().read(status: 500, body: Data(#"{"error":{"message":"Internal error"}}"#.utf8), receivedAt: Self.moment)
        }
    }
}
