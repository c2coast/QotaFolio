import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// The list of hidden accounts as the app stores it and reads it back, on invented accounts.
struct HiddenAccountsTests {
    let first = AccountID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
    let third = AccountID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!)

    @Test("The app stores the list as 1.0.0 did, lower-case ids in order, and reads back the same set")
    func theListKeepsTheShapeOfVersionOne() {
        let stored = HiddenAccounts.stored([third, first])

        #expect(stored == ["00000000-0000-0000-0000-00000000000a", "00000000-0000-0000-0000-00000000000c"])
        #expect(HiddenAccounts.ids(stored: stored) == [first, third])
        #expect(HiddenAccounts.ids(stored: ["not-an-id"]).isEmpty)
        #expect(HiddenAccounts.ids(stored: nil).isEmpty)
    }

    @Test("The key is the one version 1.0.0 wrote")
    func theKeyIsVersionOnes() {
        #expect(HiddenAccounts.key == "settings.accountVisibility.hiddenAccountIDs.v1")
    }
}
