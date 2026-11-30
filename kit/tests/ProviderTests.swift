import Foundation
import Kit
import Testing

/// A provider is what its folder's `provider.json` says. The words are version 1.0.0's: its `catalog.json`
/// wrote `anthropic` and `openai`, the store and every Keychain envelope keep them, and version 1.4.0 named
/// the two "Anthropic" and "ChatGPT" in the app and "Claude" and "ChatGPT" in `qota status`. A provider's id
/// changed in its `provider.json` would leave the store's accounts unread, so the two words are held here.
@Suite("The providers")
struct ProviderTests {
    @Test(arguments: [("anthropic", "Anthropic", "Claude"), ("openai", "ChatGPT", "ChatGPT")])
    func `each word version 1.0.0 wrote names a provider, with the names 1.4.0 said`(_ word: String, _ name: String, _ product: String) throws {
        let provider = try #require(Provider(rawValue: word))
        #expect(provider.rawValue == word)
        #expect(provider.name == name)
        #expect(provider.product == product)
    }

    /// A provider's id is lower-case letters and digits, so a word with a hyphen is one no folder can name,
    /// whatever folders a later build adds.
    @Test func `a word no provider's folder names is no provider`() {
        #expect(Provider(rawValue: "a-later-provider") == nil)
        #expect(Provider(rawValue: "Anthropic") == nil)
        #expect(Provider(rawValue: "") == nil)
    }
}
