import Foundation
import QotaFolioCore
@testable import QotaFolioKit
import Testing

/// Claude's refresh request and the reading of its answer. Every expected value is worked by hand: a JSON body with
/// the client id, the grant type and the refresh token, its quote escaped, and an answer whose new access token lasts
/// the seconds it says from the moment it came.
@Suite("Claude's refresh")
struct AnthropicRefreshTests {
    static let moment = Date(timeIntervalSinceReferenceDate: 817_732_800)

    @Test("The request is a JSON POST to the token address with the refresh token")
    func request() {
        let request = AnthropicRefresh().request(refreshing: SecretString(#"refresh"1"#))
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://platform.claude.com/v1/oauth/token")
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json", "Content-Type": "application/json"])
        #expect(request.httpBody.map { String(decoding: $0, as: UTF8.self) }
            == #"{"client_id":"9d1c250a-e61b-44d9-88ed-5944d1962f5e","grant_type":"refresh_token","refresh_token":"refresh\"1"}"#)
    }

    @Test("An answer with a new pair runs out the seconds it says after it came")
    func answer() throws {
        let delta = try AnthropicRefresh().read(
            status: 200, body: Data(#"{"access_token":"access-2","refresh_token":"refresh-2","expires_in":28800}"#.utf8),
            receivedAt: Self.moment
        )
        #expect(delta.expiresAt == Self.moment + 28_800)
        #expect(delta.refreshToken?.isEmpty == false && delta.account == nil)
    }

    @Test("invalid_grant refuses the sign-in, and any other answer without a whole pair is one to try again")
    func refusals() {
        let refresh = AnthropicRefresh()
        #expect(throws: TokenRefreshError.permanent(OAuthRefusal(error: "invalid_grant", description: nil))) {
            try refresh.read(status: 400, body: Data(#"{"error":"invalid_grant"}"#.utf8), receivedAt: Self.moment)
        }
        #expect(throws: TokenRefreshError.transient(OAuthRefusal(error: "refresh_token_reused", description: nil))) {
            try refresh.read(status: 400, body: Data(#"{"error":"refresh_token_reused"}"#.utf8), receivedAt: Self.moment)
        }
        for (status, body) in [(503, ""), (400, "<html>Bad Request</html>"), (200, #"{"access_token":"access-2","expires_in":28800}"#)] {
            #expect(throws: TokenRefreshError.transient(nil)) {
                try refresh.read(status: status, body: Data(body.utf8), receivedAt: Self.moment)
            }
        }
    }

    /// Anthropic's answer to a refresh token it does not honour, as a capture of the token endpoint gave it in
    /// anthropics/claude-code issue 54443: status 400, 85 bytes, whose SHA-256 the issue names and this text matches.
    @Test("Anthropic's refusal of a refresh token carries its code and its description")
    func anthropicRefusal() {
        let body = #"{"error": "invalid_grant", "error_description": "Refresh token not found or invalid"}"#
        #expect(body.utf8.count == 85)
        let error = #expect(throws: TokenRefreshError.self) {
            try AnthropicRefresh().read(status: 400, body: Data(body.utf8), receivedAt: Self.moment)
        }
        guard case .permanent(let refusal)? = error else { Issue.record("\(String(describing: error))"); return }
        #expect(refusal.error == .said("invalid_grant"))
        #expect(refusal.description == .said("Refresh token not found or invalid"))
    }
}
