import Foundation
@testable import QotaFolioKit
import Testing

/// A sign-in's item as version 1.4.0 writes it. The owner's sign-ins are such items, so the vault
/// reads them, and writes what 1.4.0 reads. The items are
/// written by hand from the format in `Envelopes`, and each sign-in below is worked by hand from the
/// same values.
@Suite("A sign-in's item, as 1.4.0 writes it")
struct EnvelopeTests {
    static let anthropic = StoredTokenEnvelope(
        revision: Bench.first, receivedAt: Bench.now - 28_800, provider: .anthropic,
        accessToken: SecretString("access-1"), refreshToken: SecretString("refresh-1"), expiresAt: Bench.now - 60, account: nil
    )

    static let openai = StoredTokenEnvelope(
        revision: Bench.second, receivedAt: Bench.now - 600, provider: .openai,
        accessToken: SecretString("access-home"), refreshToken: SecretString("refresh-home"),
        expiresAt: Bench.now + 3_000, account: SecretString("account-home")
    )

    static let openaiWithNoExpiry = StoredTokenEnvelope(
        revision: Bench.second, receivedAt: Bench.now - 600, provider: .openai,
        accessToken: SecretString("access-home"), refreshToken: SecretString("refresh-home"),
        expiresAt: nil, account: SecretString("account-home")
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

    /// An item that does not read is left alone by the sweep. One read as another provider's would lose its account its
    /// sign-in. The first pair is the control: the same item with both words right reads.
    @Test("An item whose provider no folder names, or whose two words differ, does not read")
    func theTwoWords() throws {
        func item(_ provider: String, _ payloadType: String) -> Data {
            Envelopes.written([
                "schemaVersion": 1, "revision": ["rawValue": "00000000-0000-4000-8000-0000000000C1"], "receivedAt": Bench.now,
                "provider": provider, "payloadType": payloadType, "accessToken": "access", "refreshToken": "refresh",
                "expiresAt": Bench.now + 3_600, "accessExpiresAt": Bench.now + 3_600, "chatGPTAccountID": "account",
            ])
        }
        #expect(try StoredTokenCoder.decode(item("anthropic", "anthropic")).provider == .anthropic)
        for (provider, payloadType) in [("a-later-provider", "a-later-provider"), ("anthropic", "openai"), ("openai", "anthropic")] {
            #expect(throws: (any Error).self, "\(provider), \(payloadType)") { try StoredTokenCoder.decode(item(provider, payloadType)) }
        }
    }
}
