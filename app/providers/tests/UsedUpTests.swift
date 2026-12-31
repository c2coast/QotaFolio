import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// A limit that is used up in Claude's answer, and what its reading then is. The provider sends an amount twice, whole in
/// `percent` and in tenths in `percent_precise`, and the whole one can stand at 99 while the tenths say 100.0. Every
/// answer is made up, and each amount is worked out from what the two figures mean. What a person then meets is held by
/// `CardsTests`, on the recording `week-used-up-in-tenths`.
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
}
