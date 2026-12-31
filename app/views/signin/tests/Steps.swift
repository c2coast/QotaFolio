import Foundation
@testable import QotaFolioKit

/// The steps of a sign-in, for the tests of where it shows. A test of every step runs on each of `all`.
enum Steps {
    private static let page = URL(string: "https://example.com/authorize")!
    static let browser = AccountFlowPhase.waitingInBrowser(authorizationURL: page)
    static let code = code(expiring: 900)
    static let refused = AccountFlowPhase.failed(.signIn(.denied))
    static let outOfTime = AccountFlowPhase.failed(.signIn(.deadlineExpired))
    static let outOfReach = AccountFlowPhase.failed(.signIn(.startFailed(.transport)))
    static let alreadyAdded = AccountFlowPhase.failed(.alreadyConnected(accountName: "Work"))
    static let live: [AccountFlowPhase] = [.naming, .starting, browser, code, .exchanging, .storing]
    static let all = live + [refused, outOfTime]

    static func code(expiring second: TimeInterval) -> AccountFlowPhase {
        .awaitingDeviceCode(userCode: "ABCD-EFGH", verificationURL: page, expiresAt: Date(timeIntervalSinceReferenceDate: second))
    }
}
