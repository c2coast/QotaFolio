import Foundation
import QotaFolioCore
import Testing

/// A sign-in's item as version 1.4.0 writes it. The owner's sign-ins are such items, so a later change
/// to the vault's insides must still read them, and must still write what 1.4.0 reads. The items are
/// written by hand from the format in `Envelopes`, and each sign-in below is worked by hand from the
/// same values.
@Suite("A sign-in's item, as 1.4.0 writes it")
struct EnvelopeTests {
    static let anthropic = StoredTokenEnvelope(
        revision: Bench.first, receivedAt: Bench.now - 28_800, provider: .anthropic,
        payload: .anthropic(accessToken: SecretString("access-1"), refreshToken: SecretString("refresh-1"), expiresAt: Bench.now - 60)
    )

    static let openai = StoredTokenEnvelope(
        revision: Bench.second, receivedAt: Bench.now - 600, provider: .openai,
        payload: .openai(
            accessToken: SecretString("access-home"), refreshToken: SecretString("refresh-home"),
            chatGPTAccountID: SecretString("account-home"), accessExpiresAt: Bench.now + 3_000
        )
    )

    static let openaiWithNoExpiry = StoredTokenEnvelope(
        revision: Bench.second, receivedAt: Bench.now - 600, provider: .openai,
        payload: .openai(
            accessToken: SecretString("access-home"), refreshToken: SecretString("refresh-home"),
            chatGPTAccountID: SecretString("account-home"), accessExpiresAt: nil
        )
    )

    static let openaiItem = Envelopes.openai(
        revision: Bench.second, receivedAt: Bench.now - 600, access: "access-home", refresh: "refresh-home",
        account: "account-home", accessExpiresAt: Bench.now + 3_000
    )

    static let openaiItemWithNoExpiry = Envelopes.openai(
        revision: Bench.second, receivedAt: Bench.now - 600, access: "access-home", refresh: "refresh-home",
        account: "account-home", accessExpiresAt: nil
    )

    @Test("An Anthropic item reads as its sign-in")
    func anthropicReads() throws {
        #expect(try StoredTokenCoder.decode(Bench.expired) == Self.anthropic)
    }

    @Test("An OpenAI item reads as its sign-in, with the access token's expiry and without it")
    func openaiReads() throws {
        #expect(try StoredTokenCoder.decode(Self.openaiItem) == Self.openai)
        #expect(try StoredTokenCoder.decode(Self.openaiItemWithNoExpiry) == Self.openaiWithNoExpiry)
    }

    @Test("What this build writes for a sign-in is the item 1.4.0 writes")
    func writesWhat140Writes() throws {
        #expect(try Envelopes.document(StoredTokenCoder.encode(Self.anthropic)) == Envelopes.document(Bench.expired))
        #expect(try Envelopes.document(StoredTokenCoder.encode(Self.openai)) == Envelopes.document(Self.openaiItem))
        #expect(
            try Envelopes.document(StoredTokenCoder.encode(Self.openaiWithNoExpiry))
                == Envelopes.document(Self.openaiItemWithNoExpiry)
        )
    }
}
