import Foundation
@testable import QotaFolioKit
import Testing

/// Which moments of a sign-in hold a new version from installing, each worked out by hand from what the person is
/// doing: a sign-in that waits on him or is finishing holds it, and one he names in the panel or that is over does not.
struct SignInHoldTests {
    let page = URL(string: "https://example.com/authorize")!

    @Test("A sign-in that waits in the browser, on a code, or is finishing holds the install")
    func holds() {
        let waiting: [AccountFlowPhase] = [
            .starting, .waitingInBrowser(authorizationURL: page),
            .awaitingDeviceCode(userCode: "ABCD-EFGH", verificationURL: page, expiresAt: Date(timeIntervalSinceReferenceDate: 0)),
            .exchanging, .storing,
        ]
        #expect(waiting.allSatisfy { $0.holdsAnUpdate })
    }

    @Test("Naming an account in the panel, a sign-in that connected and one that failed hold nothing")
    func holdsNothing() {
        #expect(![AccountFlowPhase.naming, .connected, .failed(.denied), .failed(.deadlineExpired)].contains { $0.holdsAnUpdate })
    }
}
