import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// A limit that is used up in Claude's answer, from the answer to what a person meets. The provider sends an amount
/// twice, whole in `percent` and in tenths in `percent_precise`, and the whole one can stand at 99 while the tenths say
/// 100.0. Every answer is made up, and each amount is worked out from what the two figures mean.
@Suite("A limit that is used up in Claude's answer")
struct UsedUpTests {
    /// Tue 1 Dec 2026 10:00 UTC, when the fixtures' answers came.
    static let moment = FixtureTests.moment

    static func read(_ answer: Data) throws -> SentReading {
        try ProviderParts.of(.anthropic).parse(answer, FixtureTests.account, moment)
    }

    /// The limits of an answer whose rows are these.
    static func limits(_ rows: String...) throws -> [SentReading.Limit] {
        try read(Data(#"{"limits": [\#(rows.joined(separator: ", "))]}"#.utf8)).limits
    }

    /// The last three are tenths that do not belong to the whole percent beside them, as on another scale: 3400 is 34
    /// percent in hundredths.
    @Test("The week is used up when its tenths say 100 or more beside a whole 99 or more, and is its whole percent otherwise", arguments: [
        (#""percent": 99, "percent_precise": 100.0"#, 100),
        (#""percent": 99, "percent_precise": 99.9"#, 99),
        (#""percent": 34, "percent_precise": 33.6"#, 34),
        (#""percent": 100, "percent_precise": 104.2"#, 100),
        (#""percent": 99"#, 99),
        (#""percent": 99, "percent_precise": null"#, 99),
        (#""percent": 99, "percent_precise": "full""#, 99),
        (#""percent": 98, "percent_precise": 100.0"#, 98),
        (#""percent": 34, "percent_precise": 100.0"#, 34),
        (#""percent": 34, "percent_precise": 3400"#, 34),
    ] as [(String, Double)])
    func week(figures: String, used: Double) throws {
        #expect(try Self.limits(#"{"kind": "weekly_all", \#(figures)}"#).map(\.used) == [used])
    }

    @Test("The session, the week and a model's week are each used up by their tenths")
    func eachKind() throws {
        let limits = try Self.limits(
            #"{"kind": "session", "percent": 99, "percent_precise": 100.0}"#,
            #"{"kind": "weekly_all", "percent": 99, "percent_precise": 100.0}"#,
            #"{"kind": "weekly_scoped", "percent": 99, "percent_precise": 100.0, "scope": {"model": {"display_name": "Fable"}}}"#)
        #expect(limits.map(\.kind) == [Limit.Kind(model: nil, period: .session), .week, .modelWeek("Fable")])
        #expect(limits.map(\.used) == [100, 100, 100])
    }

    @Test("A row with no whole percent is no limit, whatever its tenths say")
    func noPercent() throws {
        let limits = try Self.limits(#"{"kind": "session", "percent": 12}"#, #"{"kind": "weekly_all", "percent_precise": 100.0}"#)
        #expect(limits.map(\.kind) == [Limit.Kind(model: nil, period: .session)])
    }

    /// The fixture's week stands at 99 with tenths of 100.0 and resets Thu 3 Dec 21:00, its session is at 22 and Fable's
    /// week at 81. The words are those that `AccountNowTests.spentWeek` holds for a week of the record that read 100.
    @Test("The card says the week is spent and when it is back, and the battery is empty and says the same")
    func whatAPersonMeets() throws {
        let sent = try Self.read(Data(contentsOf: FixtureTests.root.appending(path: "providers/claude/fixtures/week-used-up-in-tenths.raw.json")))
        let account = Account(id: FixtureTests.account, provider: .anthropic, name: "Work", order: 0, status: .connected, identity: nil)
        let now = AccountNow(account, readings: [sent], asked: nil, words: TimeWords(timeZone: .gmt, now: Self.moment))
        #expect(now.note == .warning("Back at Thu 21:00"))
        #expect(now.reading?.usedUp?.limit == .week)
        #expect(now.reading?.rows.map(\.spoken) == [
            "Weekly, 100% used, resets Thu 21:00, spent.",
            "Fable, 81% used, resets Thu 21:00, waits on the week.",
            "Session, 22% used, resets Tue 13:00.",
        ])

        let strip = Strip(.filled, visible: [account], session: false) { _ in now }
        #expect(strip.batteries == [Battery(fill: .init(left: 0, level: .nearlyGone))])
        #expect(strip.tooltip == "Work week spent, back Thu 21:00")
        #expect(strip.spoken == "QotaFolio. Work: week spent, back Thu 21:00.")
    }
}
