import Foundation
@testable import QotaFolioKit
import Testing

/// What Swift prints of a sign-in, in each of the ways it prints a value. A log line, a failed test or a crash report prints
/// whatever it is handed, so none of them may show a token.
@Suite("A secret cannot be printed")
struct SecretTests {
    static let access = "access-4KQ2W9", refresh = "refresh-8XJ5M3", account = "account-2VB7T1"

    /// A value as interpolation, `describing`, `reflecting`, its mirror and `dump` each print it, alone, in an optional and
    /// in a list.
    static func printed<Value>(_ value: Value) -> [String] {
        func ways<Printed>(_ value: Printed) -> [String] {
            var dumped = ""
            dump(value, to: &dumped)
            return ["\(value)", String(describing: value), String(reflecting: value), dumped,
                    Mirror(reflecting: value).children.map { "\($0.value)" }.joined()]
        }
        return ways(value) + ways(Optional(value)) + ways([value])
    }

    static func shows(_ value: some Any) -> [String] {
        printed(value).filter { text in [access, refresh, account].contains(where: text.contains) }
    }

    /// The control: the same three texts, held as plain strings.
    private struct Bare {
        let access = SecretTests.access, refresh = SecretTests.refresh, account = SecretTests.account
    }

    @Test("A SecretString, a sign-in's tokens and the token the vault hands out show none of what they hold")
    func nothingShows() {
        #expect(Self.shows(Bare()).count == 15, "each way must show a plain string, or this test sees nothing")

        let secret = SecretString(Self.access)
        #expect(Self.shows(secret) == [])
        #expect("\(secret)" == "<redacted>")
        #expect(Self.shows(OAuthTokenSet(
            provider: .openai, accessToken: secret, refreshToken: SecretString(Self.refresh), expiresAt: Bench.now,
            account: SecretString(Self.account))) == [])
        #expect(Self.shows(ValidAccessToken(
            provider: .openai, accessToken: secret, account: SecretString(Self.account), revision: Bench.first)) == [])
    }
}
