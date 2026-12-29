import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// Whose account a ChatGPT grant is: a digest of the account id its token carries. The digest is the key the
/// account was added under, so a grant made by any later version must give the same bytes, or a reconnect
/// would take the same account for another. Each expected key is SHA-256 of the id, worked with `shasum -a 256`.
@Suite("ChatGPT's account identity")
struct AccountIdentityTests {
    @Test("The key is the SHA-256 of the account id, in hex, and nothing else of the grant")
    func digest() throws {
        let identity = try #require(OpenAIAccountIdentity.make(chatGPTAccountID: SecretString("acct_abc")))
        #expect(identity == ProviderAccountIdentity(
            accountKey: "sha256:89bf4163704db27ea35e95732ffc67fd066329ff45c7a23c15adea9c4c8757a8",
            organizationKey: nil,
            emailAddress: nil
        ))
        let other = try #require(OpenAIAccountIdentity.make(chatGPTAccountID: SecretString("acct_xyz")))
        #expect(other.accountKey == "sha256:51f65205f8611626fe20055e54a6af1b65f8b7f9aedb79860f9f9e13e1f3eeb3")
        #expect(!identity.isSameAccount(as: other))
    }

    @Test("Space around the id does not change the key, and an id of space alone is no identity")
    func trimmed() throws {
        let spaced = try #require(OpenAIAccountIdentity.make(chatGPTAccountID: SecretString("  acct_abc\n")))
        #expect(spaced.accountKey == "sha256:89bf4163704db27ea35e95732ffc67fd066329ff45c7a23c15adea9c4c8757a8")
        #expect(OpenAIAccountIdentity.make(chatGPTAccountID: SecretString("   ")) == nil)
    }
}
