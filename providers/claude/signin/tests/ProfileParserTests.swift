import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// Whose account a Claude grant is, read from the profile's answer. The account's uuid is its identity, which
/// a reconnect compares with the one the account was added under, so it must read the same from every answer
/// the provider has sent. The cases are 1.0.0's, written by hand.
@Suite("Claude's profile")
struct ProfileParserTests {
    @Test("The account and the organization are read where the provider puts them, and the email beside them is not")
    func whole() throws {
        let identity = try AnthropicProfileParser.parse(Data(
            #"{"account":{"uuid":"acct-1","email_address":"a@example.com"},"organization":{"uuid":"org-1"}}"#.utf8
        ))
        #expect(identity == Account.ProviderIdentity(accountKey: "acct-1", organizationKey: "org-1"))
    }

    @Test(
        "An email never decides who the account is, wherever and however the provider spells it",
        arguments: [
            #"{"account":{"uuid":"a","email_address":"x@example.com"}}"#,
            #"{"account":{"uuid":"a","emailAddress":"x@example.com"}}"#,
            #"{"account":{"uuid":"a","email":"x@example.com"}}"#,
            #"{"account":{"uuid":"a"},"email_address":"x@example.com"}"#,
        ]
    )
    func email(_ answer: String) throws {
        let identity = try AnthropicProfileParser.parse(Data(answer.utf8))
        #expect(identity == Account.ProviderIdentity(accountKey: "a", organizationKey: nil))
    }

    @Test(
        "A profile with no account uuid says nothing the app can use",
        arguments: [#"{"organization":{"uuid":"org"}}"#, #"{"account":{"uuid":"  "}}"#, "{}", "not-json"]
    )
    func anonymous(_ answer: String) {
        #expect {
            try AnthropicProfileParser.parse(Data(answer.utf8))
        } throws: { error in
            guard case UsageProviderError.invalidPayload = error else { return false }
            return true
        }
    }
}
