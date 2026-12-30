import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What VoiceOver speaks when a step of signing in arrives. Every sentence is written by hand.
@Suite("What is said when a step of signing in arrives")
struct ArrivalWordsTests {
    private func said(_ phase: AccountFlowPhase, _ provider: Provider = .anthropic) -> String? {
        addFlowArrivalAnnouncement(phase, provider: provider, now: ContinuousClock.now)
    }

    @Test("Each step that has something to say says it, and the two in the middle say nothing")
    func steps() throws {
        #expect(said(.naming) == "Add an account")
        #expect(said(.starting) == "Starting sign-in to Anthropic")
        let page = try #require(URL(string: "https://claude.ai/oauth/authorize?state=secret"))
        #expect(said(.waitingInBrowser(authorizationURL: page)) == "Finish signing in to claude.ai in your browser. QotaFolio is waiting.")
        #expect(said(.awaitingDeviceCode(userCode: "AB-1", verificationURL: page, expiresAt: .distantFuture), .openai)
            == "Enter this code on the ChatGPT authorization page in your browser: A, B, hyphen, 1")
        #expect(said(.exchanging) == nil && said(.storing) == nil)
    }

    @Test("A sign-in that did not go through says its title, and one for another account says what became of each", arguments: [
        (.signIn(.deadlineExpired), "This sign-in request expired"),
        (.storageUnavailable, "Your Keychain is locked"),
        (.anotherAccount(accountName: "Work"),
         "This sign-in was for another account. Nothing changed for Work. You can add the other account as a new one."),
    ] as [(AccountFlowFailure, String)])
    func failures(_ failure: AccountFlowFailure, _ sentence: String) {
        #expect(said(.failed(failure)) == sentence)
    }
}
