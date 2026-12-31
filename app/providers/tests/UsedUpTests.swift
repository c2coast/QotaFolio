import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// A limit that is used up in Claude's answer: what its reading then is, and when the alert finds it back. The provider
/// sends an amount twice, whole in `percent` and in tenths in `percent_precise`, and the whole one can stand at 99 while
/// the tenths say 100.0. Every answer is made up, and each amount is worked out from what the two figures mean. What the
/// card and the batteries then say is held by `CardsTests`, on the recording `week-used-up-in-tenths`.
@Suite("A limit that is used up in Claude's answer")
struct UsedUpTests {
    /// Tue 1 Dec 2026 10:00 UTC, when the fixtures' answers came.
    static let moment = FixtureTests.moment

    static func read(_ answer: Data, at: Date = moment) throws -> SentReading {
        try ProviderParts.of(.anthropic).parse(answer, FixtureTests.account, at)
    }

    /// The limits of an answer whose rows are these.
    static func limits(_ rows: String...) throws -> [SentReading.Limit] {
        try read(Data(#"{"limits": [\#(rows.joined(separator: ", "))]}"#.utf8)).limits
    }

    /// The last three are tenths that do not belong to the whole percent beside them, as on another scale: 3400 is 34
    /// percent counted in hundredths of a percent.
    @Test("A week at 99 with tenths of 100 or more reads 100, and every other week reads its whole percent", arguments: [
        (#""percent": 99, "percent_precise": 100.0"#, 100),
        (#""percent": 99, "percent_precise": 99.9"#, 99),
        (#""percent": 34, "percent_precise": 33.6"#, 34),
        (#""percent": 100, "percent_precise": 99.6"#, 100),
        (#""percent": 100, "percent_precise": 104.2"#, 100),
        (#""percent": 104, "percent_precise": 104.2"#, 104),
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

    @Test("The session, the week and a model's week at 99 with tenths of 100.0 each read 100")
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

    /// The alert "a spent limit is back", from the answers themselves. The first is of Tue 1 Dec 10:00 and says 99 with
    /// tenths of 100.0, so the week reads 100. The second, five minutes later, reads 99 before the same reset, Thu 3 Dec
    /// 21:00: nothing gave the week back. The third and the fourth come after that reset, in the new week.
    @Test("A week at 99 whose tenths leave 100.0 is not back, and is back once when it resets", arguments: [
        #""percent": 99, "percent_precise": 99.9"#,
        #""percent": 99"#,
    ])
    func notBackByADip(second: String) throws {
        let reset = Self.moment.addingTimeInterval(59 * 3600)
        func week(_ figures: String, resets: String, at: Date) throws -> Reading {
            try Self.read(Data(#"{"limits": [{"kind": "weekly_all", \#(figures), "resets_at": "\#(resets)"}]}"#.utf8), at: at).reading
        }
        let readings = [
            try week(#""percent": 99, "percent_precise": 100.0"#, resets: "2026-12-03T21:00:00Z", at: Self.moment),
            try week(second, resets: "2026-12-03T21:00:00Z", at: Self.moment + 300),
            try week(#""percent": 2, "percent_precise": 1.6"#, resets: "2026-12-10T21:00:00Z", at: reset + 300),
            try week(#""percent": 2, "percent_precise": 1.7"#, resets: "2026-12-10T21:00:00Z", at: reset + 600),
        ]
        #expect(SpentLimitBack.newest(in: readings[...1]).isEmpty)
        #expect(readings.indices.flatMap { SpentLimitBack.newest(in: readings[...$0]) }
            == [SpentLimitBack(account: FixtureTests.account, limit: .week, spentUntil: ResetTime(reset), how: .reset)])
    }

    /// A limit that the provider gives back early can come with no reset time, as a period that has not started. The
    /// first answer is of Tue 1 Dec 10:00, with the week at 100 until Thu 3 Dec 21:00. The next two, five and ten
    /// minutes later, say 0 and name no reset.
    @Test("A week at 0 with no reset time, before the reset's time, is back early, once")
    func backEarlyWithNoResetTime() throws {
        let reset = Self.moment.addingTimeInterval(59 * 3600)
        func week(_ figures: String, at: Date) throws -> Reading {
            try Self.read(Data(#"{"limits": [{"kind": "weekly_all", \#(figures)}]}"#.utf8), at: at).reading
        }
        let readings = [
            try week(#""percent": 100, "resets_at": "2026-12-03T21:00:00Z""#, at: Self.moment),
            try week(#""percent": 0, "resets_at": null"#, at: Self.moment + 300),
            try week(#""percent": 0"#, at: Self.moment + 600),
        ]
        #expect(readings.indices.flatMap { SpentLimitBack.newest(in: readings[...$0]) }
            == [SpentLimitBack(account: FixtureTests.account, limit: .week, spentUntil: ResetTime(reset), how: .banked)])
    }
}
