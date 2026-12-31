import Kit
@testable import QotaFolioKit
import Testing

/// A move among the accounts that a place shows, worked out by hand on lists of a few letters. A letter in brackets is an
/// account that the place does not show.
@Suite("Moving an account")
struct AccountMoveTests {
    /// A list as a test writes it, such as `A (B) C`.
    struct Written {
        let all: [AccountID]
        let shown: [AccountID]

        init(_ words: String) {
            let words = words.split(separator: " ")
            all = words.map { AccountID($0.filter(\.isLetter)) }
            shown = words.filter { !$0.hasPrefix("(") }.map { AccountID(String($0)) }
        }
    }

    struct Case: Sendable, CustomTestStringConvertible {
        let list: String
        let account: String
        let way: AccountWay
        /// The order after it with the new position and the count, or nil when nothing moves.
        let after: String?
        var testDescription: String { "\(account) \(way) in \(list)" }
    }

    static let cases = [
        // Settings, and a panel with nothing hidden.
        Case(list: "A B C", account: "C", way: .toTop, after: "C A B, 1 of 3"),
        Case(list: "A B C", account: "C", way: .up, after: "A C B, 2 of 3"),
        Case(list: "A B C", account: "A", way: .down, after: "B A C, 2 of 3"),
        Case(list: "A B C", account: "B", way: .down, after: "A C B, 3 of 3"),
        Case(list: "A B C", account: "A", way: .toTop, after: nil),
        Case(list: "A B C", account: "A", way: .up, after: nil),
        Case(list: "A B C", account: "C", way: .down, after: nil),
        Case(list: "A", account: "A", way: .down, after: nil),
        // A carried card. The two gaps beside it are its own place.
        Case(list: "A B C D", account: "B", way: .toGap(0), after: "B A C D, 1 of 4"),
        Case(list: "A B C D", account: "B", way: .toGap(1), after: nil),
        Case(list: "A B C D", account: "B", way: .toGap(2), after: nil),
        Case(list: "A B C D", account: "B", way: .toGap(3), after: "A C B D, 3 of 4"),
        Case(list: "A B C D", account: "B", way: .toGap(4), after: "A C D B, 4 of 4"),
        Case(list: "A B C D", account: "B", way: .toGap(9), after: "A C D B, 4 of 4"),
        // The panel passes over a hidden account, which keeps its place, and counts the visible ones.
        Case(list: "A (B) C D", account: "C", way: .up, after: "C B A D, 1 of 3"),
        Case(list: "A (B) C D", account: "A", way: .down, after: "C B A D, 2 of 3"),
        Case(list: "A (B) C D", account: "D", way: .toTop, after: "D B A C, 1 of 3"),
        Case(list: "(A) B C", account: "C", way: .toTop, after: "A C B, 1 of 2"),
        Case(list: "(A) B C", account: "B", way: .up, after: nil),
        Case(list: "A B (C)", account: "B", way: .down, after: nil),
        // An account that the place does not show does not move there.
        Case(list: "A (B) C", account: "B", way: .toTop, after: nil),
    ]

    @Test("The order, the new position and the count, or nothing when the account stays", arguments: cases)
    func moves(_ expected: Case) {
        let list = Written(expected.list)
        let move = AccountMove(AccountID(expected.account), expected.way, among: list.shown, of: list.all)
        #expect(move.map { "\($0.order.map(\.rawValue).joined(separator: " ")), \($0.position) of \($0.count)" } == expected.after)
    }

    /// Settings shows every account and the panel the visible ones, so one press has two answers when one is hidden between.
    @Test("With a hidden account above it, Move Up in Settings passes the hidden one, and in the panel the visible one")
    func oneListInTwoPlaces() throws {
        let list = Written("A (B) C")
        let panel = try #require(AccountMove(AccountID("C"), .up, among: list.shown, of: list.all))
        let settings = try #require(AccountMove(AccountID("C"), .up, among: list.all, of: list.all))
        #expect(panel.order.map(\.rawValue) == ["C", "B", "A"] && settings.order.map(\.rawValue) == ["A", "C", "B"])
        #expect(AccountActionWords.moved("Work", panel) == "Moved Work to position 1 of 2")
        #expect(AccountActionWords.moved("Work", settings) == "Moved Work to position 2 of 3")
    }
}
