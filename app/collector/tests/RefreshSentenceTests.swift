import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// The sentence VoiceOver speaks when a Refresh is over. Each expected sentence is written out by hand, word for word,
/// from what the panel says: an account it shows and that was not read is counted, whatever the reason, and an account
/// a person hid is never spoken of.
@Suite("The sentence after a Refresh")
struct RefreshSentenceTests {
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let shown: [AccountID]
        let read: Set<AccountID>
        let says: String
    }

    static let work = AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A1")!)
    static let home = AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A2")!)
    static let club = AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000A3")!)

    static let cases = [
        Case(testDescription: "every account shown was read", shown: [work, home], read: [work, home], says: "Usage updated"),
        Case(testDescription: "one read and two failed", shown: [work, home, club], read: [work],
             says: "Refresh completed with 2 accounts unavailable; cached data shown"),
        Case(testDescription: "one read and one still waiting for its first reading", shown: [work, home], read: [work],
             says: "Refresh completed with 1 accounts unavailable; cached data shown"),
        Case(testDescription: "a hidden account failed, and the one shown was read", shown: [work], read: [work], says: "Usage updated"),
        Case(testDescription: "a hidden account was read, and the one shown failed", shown: [work], read: [home],
             says: "Refresh completed with 1 accounts unavailable; cached data shown"),
        Case(testDescription: "every account is hidden", shown: [], read: [work, home], says: "Refresh completed. No accounts are visible."),
        Case(testDescription: "every account is hidden, and none was read", shown: [], read: [], says: "Refresh completed. No accounts are visible."),
    ]

    @Test("It counts the accounts shown that were not read, and no hidden one", arguments: cases)
    func theSentence(_ refresh: Case) {
        #expect(RefreshSentence.after(shown: refresh.shown, read: refresh.read) == refresh.says)
    }
}
