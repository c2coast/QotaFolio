import Foundation
import QotaFolioCore
import Testing

/// Claude's refresh, as version 1.4.0 sent and read it. Every expected value is worked by hand from 1.4.0's
/// refresh request and decoder: a JSON body with the client id, the grant type and the refresh token, its quote
/// escaped, and an answer whose new access token lasts the seconds it says from the moment it came.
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
        #expect(throws: TokenRefreshError.permanent) {
            try refresh.read(status: 400, body: Data(#"{"error":"invalid_grant"}"#.utf8), receivedAt: Self.moment)
        }
        for (status, body) in [(400, #"{"error":"refresh_token_reused"}"#), (503, ""), (200, #"{"access_token":"access-2","expires_in":28800}"#)] {
            #expect(throws: TokenRefreshError.transient) {
                try refresh.read(status: status, body: Data(body.utf8), receivedAt: Self.moment)
            }
        }
    }
}
