import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// What a card shows for each standing and each face, a case for each standing and face, worked by hand, on an account made up here.
///
/// The account was read Wed 3 Dec 2025 at 12:00 UTC, with its week at 47 used and resetting Fri 5 Dec 13:00, and was asked again at
/// 12:05. The moment is 12:10. What Kit says of each standing is held by `AccountStandingTests`. Here it is only told apart.
@Suite("What a card shows")
struct CardPartsTests {
    /// 3 December 2025, this hour and minute.
    static func at(_ hour: Double, _ minute: Double, day: Double = 3) -> Date { Date(timeIntervalSince1970: 1_764_720_000 + ((day - 3) * 24 * 60 + hour * 60 + minute) * 60) }
    static let friday = at(13, 0, day: 5)

    static func reading(week: Double? = 47, session: Double? = nil, resets: Date? = friday, plan: String? = nil) -> SentReading {
        let limits = [week.map { SentReading.Limit(kind: .week, used: $0, resets: resets) },
                      session.map { SentReading.Limit(kind: Limit.Kind(model: nil, period: .session), used: $0, resets: at(14, 0)) }]
        return SentReading(account: AccountID("work"), at: at(12, 0), limits: limits.compactMap(\.self), plan: plan)
    }

    static func now(_ reading: SentReading?, failed: NoReading? = nil, signedOut: Bool = false) -> AccountNow {
        let account = Account(id: AccountID("work"), provider: .openai, name: "Work", order: 0, status: signedOut ? .needsSignIn(failedRevision: nil) : .connected, identity: nil)
        let asked = failed.map { Asking(account: account.id, at: at(12, 5), trigger: .scheduled, took: .seconds(1), outcome: .noReading($0)) }
        return AccountNow(account, readings: reading.map { [$0] } ?? [], asked: asked, words: TimeWords(timeZone: TimeZone(identifier: "UTC")!, now: at(12, 10)))
    }

    static let slow = "No reading at Wed 12:05. The provider asked the app to slow down."
    static let broken = "No reading at Wed 12:05. The account’s setup needs a repair in Settings."
    static let waits = "Waiting for the first reading.", noLimit = "The newest reading holds no limit."
    static let asOf = AccountNow.Note.readAt("As of Wed 12:00")

    // MARK: - A line

    enum End: Equatable { case bar(percent: String, word: String?), spinner, says(String), button(AccountNow.Step), nothing }

    static func end(_ parts: CardParts) -> End {
        switch parts.end {
        case .gauge(let row, let word):
            if case .read(let read) = row.state { .bar(percent: read.percent, word: word) } else { .bar(percent: "", word: word) }
        case .spinner: .spinner
        case .sentence(let sentence): .says(sentence)
        case .button(let step): .button(step)
        case nil: .nothing
        }
    }

    struct Line: CustomTestStringConvertible {
        let testDescription: String
        let now: AccountNow
        var note: AccountNow.Note?
        let end: End
    }

    static let lines = [
        Line(testDescription: "read", now: now(reading()), end: .bar(percent: "47%", word: nil)),
        // 90 points in the 119 hours since the week began on Friday at 13:00 come to 100 after 132.2, which is Thu 01:13.
        Line(testDescription: "read, and it runs out", now: now(reading(week: 90)), note: .warning("runs out Thu 01:15"), end: .bar(percent: "90%", word: nil)),
        Line(testDescription: "read, and its week is spent", now: now(reading(week: 100)), note: .warning("Back at Fri 13:00"), end: .bar(percent: "100%", word: nil)),
        Line(testDescription: "read, and spent with no reset named", now: now(reading(week: 100, resets: nil)), note: .warning("Spent"), end: .bar(percent: "100%", word: nil)),
        Line(testDescription: "read, and its session is spent", now: now(reading(session: 100)), note: .warning("Back at Wed 14:00"), end: .bar(percent: "100%", word: "Session")),
        Line(testDescription: "waiting", now: now(nil), end: .spinner),
        Line(testDescription: "no limit", now: now(reading(week: nil)), end: .says(noLimit)),
        // Why it failed is not drawn on a line. VoiceOver says it.
        Line(testDescription: "failed, with numbers", now: now(reading(), failed: .rateLimited), note: asOf, end: .bar(percent: "47%", word: nil)),
        Line(testDescription: "failed, spent", now: now(reading(week: 100), failed: .rateLimited), note: .warning("Back at Fri 13:00"), end: .bar(percent: "100%", word: nil)),
        Line(testDescription: "failed, never read", now: now(nil, failed: .rateLimited), end: .button(.askAgain)),
        Line(testDescription: "failed on its setup, with numbers", now: now(reading(), failed: .misconfigured), note: asOf, end: .button(.openSettings)),
        Line(testDescription: "failed on its setup, never read", now: now(nil, failed: .misconfigured), end: .button(.openSettings)),
        Line(testDescription: "needs a sign-in, with numbers", now: now(reading(), signedOut: true), note: asOf, end: .button(.signIn)),
        Line(testDescription: "needs a sign-in, never read", now: now(nil, signedOut: true), end: .button(.signIn)),
    ]

    @Test("A line has a note and one thing at its end, and a button takes the bar's place", arguments: lines)
    func line(_ expected: Line) {
        let parts = CardParts(expected.now, on: .line)
        #expect(parts.note == expected.note)
        #expect(Self.end(parts) == expected.end)
        #expect(parts.plan == nil && !parts.hasMenu && parts.rows == nil && parts.aboveRows == nil && parts.under == nil && parts.opened == nil)
    }

    // MARK: - The rows

    struct Card: CustomTestStringConvertible {
        let testDescription: String
        let now: AccountNow
        var note: AccountNow.Note?
        var above: String?
        var rows: [String]?
        var under: CardParts.Under?
    }

    static let cards = [
        Card(testDescription: "read", now: now(reading(session: 20)), rows: ["Weekly", "Session"]),
        // Only a line says beside the name that its limit runs out. A card says it on the limit's row.
        Card(testDescription: "read, and it runs out", now: now(reading(week: 90)), rows: ["Weekly"]),
        Card(testDescription: "read, and its week is spent", now: now(reading(week: 100)), note: .warning("Back at Fri 13:00"), rows: ["Weekly"]),
        Card(testDescription: "waiting", now: now(nil), under: .sentence(waits, spins: true)),
        Card(testDescription: "no limit", now: now(reading(week: nil)), under: .sentence(noLimit, spins: false)),
        Card(testDescription: "failed, with numbers", now: now(reading(), failed: .rateLimited), note: asOf, above: slow, rows: ["Weekly"]),
        Card(testDescription: "failed, never read", now: now(nil, failed: .rateLimited), under: .button(.askAgain, slow)),
        Card(testDescription: "failed on its setup, with numbers", now: now(reading(), failed: .misconfigured), note: asOf, rows: ["Weekly"], under: .button(.openSettings, broken)),
        Card(testDescription: "failed on its setup, never read", now: now(nil, failed: .misconfigured), under: .button(.openSettings, broken)),
        Card(testDescription: "needs a sign-in, with numbers", now: now(reading(), signedOut: true), note: asOf, rows: ["Weekly"], under: .button(.signIn, "Needs sign-in.")),
        Card(testDescription: "needs a sign-in, never read", now: now(nil, signedOut: true), under: .button(.signIn, "Needs sign-in.")),
        // Two sentences stand as one.
        Card(testDescription: "needs a sign-in, and the provider asked the app to slow down", now: now(nil, failed: .rateLimited, signedOut: true),
             under: .button(.signIn, "\(slow) Needs sign-in.")),
    ]

    @Test("A card says why above its rows when nothing can be done, and beside the button under them when something can, opened or not", arguments: cards)
    func card(_ expected: Card) {
        for face in [CardFace.rows, .opened] {
            let parts = CardParts(expected.now, on: face)
            #expect(parts.note == expected.note)
            #expect(parts.aboveRows == expected.above)
            #expect(parts.rows?.map(\.title) == expected.rows)
            #expect(parts.under == expected.under)
            #expect(parts.end == nil && parts.hasMenu)
        }
    }

    @Test("The plan stands beside the name on a card, opened or not, and not on a line")
    func plan() {
        let read = Self.now(Self.reading(plan: "Max 20x"))
        #expect([CardFace.line, .rows, .opened].map { CardParts(read, on: $0).plan } == [nil, "Max 20x", "Max 20x"])
        #expect(CardParts(Self.now(Self.reading()), on: .rows).plan == nil)
    }

    // MARK: - The opened card

    @Test("An opened card adds the week, the plan and the money, and a closed one none of them")
    func opened() throws {
        let read = Self.now(Self.reading(plan: "Max 20x")), opened = try #require(CardParts(read, on: .opened).opened)
        #expect(opened.week != nil && opened.plan == "Max 20x" && opened.spend == "No extra usage")
        #expect(CardParts(read, on: .rows).opened == nil)
    }

    @Test("An account whose reading holds no limit opens to its plan and its money, with no week")
    func openedWithoutALimit() throws {
        let opened = try #require(CardParts(Self.now(Self.reading(week: nil, plan: "Business")), on: .opened).opened)
        #expect(opened.week == nil && opened.plan == "Business" && opened.spend == "No extra usage")
    }

    @Test("Odd: an account that was never read opens to nothing more, and VoiceOver is told all the same that a press opens its history")
    func openedNeverRead() {
        for never in [Self.now(nil), Self.now(nil, failed: .rateLimited), Self.now(nil, signedOut: true)] {
            #expect(CardParts(never, on: .opened).opened == nil)
        }
        #expect(CardFace.rows.hint == "Opens the account's history. The actions menu can move it.")
    }

    // MARK: - The mark and the weight of a note

    @Test("The mark is paler while a limit over every model is spent, and only then")
    func mark() {
        #expect(CardParts(Self.now(Self.reading(week: 100)), on: .rows).markIsPaler)
        #expect(CardParts(Self.now(Self.reading(session: 100)), on: .line).markIsPaler)
        #expect(!CardParts(Self.now(Self.reading(week: 99)), on: .rows).markIsPaler)
        #expect(!CardParts(Self.now(nil), on: .rows).markIsPaler)
    }

    @Test("Odd: an account that is spent and needs a sign-in has a pale mark, and says As of and not Back at", arguments: [CardFace.line, .rows, .opened])
    func spentAndSignedOut(face: CardFace) {
        let parts = CardParts(Self.now(Self.reading(week: 100), signedOut: true), on: face)
        #expect(parts.markIsPaler && parts.note == Self.asOf)
    }

    @Test("A note that warns is told from one that says how old the numbers are")
    func warns() {
        #expect(AccountNow.Note.warning("Spent").warns)
        #expect(!Self.asOf.warns)
    }

    // MARK: - The face

    @Test("A closed card is a line when the cards are compact and has its rows when they are regular, and an opened one is the same in both")
    func face() {
        #expect(CardFace(.compact, isOpened: false) == .line)
        #expect(CardFace(.regular, isOpened: false) == .rows)
        #expect(CardFace(.compact, isOpened: true) == .opened)
        #expect(CardFace(.regular, isOpened: true) == .opened)
    }

    @Test("VoiceOver is told what a press does and where the card can be moved")
    func hint() {
        #expect(CardFace.line.hint == "Opens the account's history. This card's own actions can move it.")
        #expect(CardFace.rows.hint == "Opens the account's history. The actions menu can move it.")
        #expect(CardFace.opened.hint == "Closes the account's history. The actions menu can move it.")
    }

    @Test("On a line the name is cut first, and on a card the plan is")
    func cut() {
        #expect([CardFace.line, .rows, .opened].map(\.nameGivesWay) == [true, false, false])
    }
}
