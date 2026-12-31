import Foundation
import Kit
import Testing

/// "A spent limit is back", the alert's condition, on the owner's readings in UTC.
@Suite("A spent limit is back")
struct SpentLimitBackTests {
    /// Every reading of the record that found a limit back from 100, read off the raw file: three
    /// weeks back at their resets, two weeks a banked reset brought back, and Fable back once at its
    /// reset and once by a banked reset.
    @Test("The record's seven, each once, and none for a limit that was not spent")
    func theRecord() {
        let seen = Record.accounts.flatMap { readings in
            readings.indices.flatMap { SpentLimitBack.newest(in: readings[...$0]) }
        }.map { "\($0.account.rawValue) \($0.limit.name ?? "week") \(Record.minute($0.spentUntil.instant)) \($0.how)" }
        #expect(seen == [
            "A week Wed 12 Nov 21:00 reset",
            "A week Wed 19 Nov 21:00 banked",
            "B week Fri 14 Nov 13:00 reset",
            "B Fable Fri 14 Nov 13:00 reset",
            "B Fable Fri 21 Nov 13:00 banked",
            "B week Fri 21 Nov 13:00 banked",
            "B week Fri 21 Nov 13:00 reset",
        ])
    }

    /// B's week and Fable came back at Fri 14 Nov 13:15:17. The reading after it, 13:30:20, finds
    /// nothing back.
    @Test("The reading that finds a limit back, and not the one after it")
    func oneEvent() throws {
        let readings = Record.accounts[1]
        let k = try #require(readings.firstIndex { $0.at == Record.moment(14, 13, 15, 17) })
        let reset = ResetTime(Record.moment(14, 13, 0))
        #expect(SpentLimitBack.newest(in: readings[...k])
            == [SpentLimitBack(account: AccountID("B"), limit: .week, spentUntil: reset, how: .reset),
                SpentLimitBack(account: AccountID("B"), limit: Record.fable, spentUntil: reset, how: .reset)])
        #expect(SpentLimitBack.newest(in: readings[...(k + 1)]).isEmpty)
    }

    /// The week spent at 100 and resetting Wed 21:00, read at 20:57 with the session. The trace
    /// samples the week every quarter-hour and the session at every poll, so the poll of 21:00
    /// keeps the session alone, and the poll of 21:03 reads the week again, at 0 with next week's
    /// reset. That poll finds the week back at its reset; the session-only reading finds nothing.
    @Test("A spent week is back at the next reading that carries it, past a reading without it")
    func pastAReadingWithoutIt() {
        let session = Limit.Kind(model: nil, period: .session), reset = ResetTime(Record.moment(26, 21, 0))
        func reading(_ hour: Int, _ minute: Int, _ limits: [Limit]) -> Reading {
            Reading(account: AccountID("S"), at: Record.moment(26, hour, minute), limits: limits)
        }
        let open = Limit(kind: session, used: Percent(0)!, resets: ResetTime(Record.moment(27, 1, 0)))
        let readings = [
            reading(20, 57, [Limit(kind: .week, used: Percent(100)!, resets: reset), open]),
            reading(21, 0, [open]),
            reading(21, 3, [Limit(kind: .week, used: Percent(0)!, resets: ResetTime(Record.moment(33, 21, 0))), open]),
        ]
        #expect(SpentLimitBack.newest(in: readings[...1]).isEmpty)
        #expect(SpentLimitBack.newest(in: readings) == [SpentLimitBack(account: AccountID("S"), limit: .week, spentUntil: reset, how: .reset)])
        let nearly = [Reading(account: AccountID("S"), at: Record.moment(26, 20, 57), limits: [Limit(kind: .week, used: Percent(99)!, resets: reset)])]
        #expect(SpentLimitBack.newest(in: nearly + readings[1...]).isEmpty)
    }

    /// A week read at 100 on Tue 25 Nov 10:00 and resetting Wed 21:00, and the next reading that carries it. The
    /// expected value of each is worked out from what gives points back: before the reset's time only a banked
    /// reset gives many, whatever reset time the reading names, and from that time on a reset brings a new week. The
    /// reset's time is kept on the minute, so in the half minute before it the reset may already have come.
    @Test("From 100 before the reset's time, a fall of a point is not back and a larger one is; from that time on any fall is", arguments: [
        ("a point, the same reset", 99, Record.moment(25, 10, 5), Record.moment(26, 21, 0), nil),
        ("more than a point, the same reset", 98.9, Record.moment(25, 10, 5), Record.moment(26, 21, 0), .banked),
        ("a point, a new reset time", 99, Record.moment(25, 10, 5), Record.moment(33, 21, 0), nil),
        ("a point, the reset's time come", 99, Record.moment(26, 21, 0), Record.moment(26, 21, 0), .reset),
        ("a point, no reset time", 99, Record.moment(25, 10, 5), nil, nil),
        ("more than a point, no reset time", 98.9, Record.moment(25, 10, 5), nil, .banked),
        ("more than a point, a new reset time", 98.9, Record.moment(25, 10, 5), Record.moment(33, 21, 0), .banked),
        ("more than a point, a new reset time, ten seconds before", 0, Record.moment(26, 20, 59, 50), Record.moment(33, 21, 0), .reset),
        ("more than a point, no reset time, ten seconds before", 0, Record.moment(26, 20, 59, 50), nil, .reset),
        ("more than a point, the same reset, ten seconds before", 98.9, Record.moment(26, 20, 59, 50), Record.moment(26, 21, 0), .banked),
        ("more than a point, a new reset time, 31 seconds before", 0, Record.moment(26, 20, 59, 29), Record.moment(33, 21, 0), .banked),
        ("more than a point, a new reset time, 30 seconds before", 0, Record.moment(26, 20, 59, 30), Record.moment(33, 21, 0), .reset),
        ("more than a point, a new reset time, 29 seconds before", 0, Record.moment(26, 20, 59, 31), Record.moment(33, 21, 0), .reset),
    ] as [(String, Double, Date, Date?, SpentLimitBack.How?)])
    func fall(_ fall: String, to used: Double, at: Date, resets: Date?, how: SpentLimitBack.How?) {
        let back = SpentLimitBack.newest(in: [Self.week(Record.moment(25, 10, 0), 100, Self.until), Self.week(at, used, resets)])
        #expect(back == (how.map { [Self.back($0)] } ?? []))
    }

    /// A provider sends a reset as an instant anywhere in a minute, and the app reads again 15 seconds after that instant,
    /// as `AdaptiveCadence` plans it. Each of the sixty instants here, Wed 20:59:30 to 21:00:29, is kept as 21:00, so some
    /// of those readings come before the reset's time, and every one of them has met the reset.
    @Test("The reading just after the instant a provider sent finds a reset, wherever in its minute the instant lies")
    func justAfterTheSentInstant() {
        let notFoundAsAReset = (0..<60).filter { second in
            let sent = Record.moment(26, 20, 59, 30) + TimeInterval(second)
            let readings = [Self.week(Record.moment(25, 10, 0), 100, sent), Self.week(sent + 15, 0, Self.next)]
            return SpentLimitBack.newest(in: readings) != [Self.back(.reset)]
        }
        #expect(notFoundAsAReset == [])
    }

    /// The same week, read again and again: each reading's time that Wednesday, its percent, or nil where it does not carry
    /// the week, the reset it names, and what that reading finds, or nil for nothing. 20:55 is before the week's reset, and
    /// 21:05 after it.
    @Test("A spent week is found back once each time, past a dip of a point, which leaves it spent", arguments: [
        ("a dip, then its reset", [(20, 45, 100, until, nil), (20, 50, 99, until, nil), (21, 5, 2, next, .reset), (21, 10, 2, next, nil)]),
        ("a dip that names no reset time, then its reset", [(20, 45, 100, until, nil), (20, 50, 99, nil, nil), (21, 5, 2, next, .reset)]),
        ("two readings of a dip, then a banked reset",
         [(20, 40, 100, until, nil), (20, 45, 99, until, nil), (20, 50, 99, until, nil), (20, 55, 40, until, .banked)]),
        ("a point down after its reset's time, read twice", [(20, 55, 100, until, nil), (21, 5, 99, until, .reset), (21, 10, 99, until, nil)]),
        ("a dip, a reading without the week, a banked reset, spent again, a dip, its reset",
         [(20, 25, 100, until, nil), (20, 30, 99, until, nil), (20, 35, nil, nil, nil), (20, 40, 40, until, .banked),
          (20, 45, 100, until, nil), (20, 50, 99, until, nil), (21, 5, 2, next, .reset), (21, 10, 3, next, nil)]),
        ("a week that never read 100", [(20, 45, 99, until, nil), (20, 50, 99, until, nil), (21, 5, 2, next, nil)]),
        ("back early with no reset time, spent again, its reset",
         [(20, 40, 100, until, nil), (20, 45, 0, nil, .banked), (20, 50, 0, nil, nil), (20, 55, 100, until, nil), (21, 5, 2, next, .reset)]),
    ] as [(String, [(Int, Int, Double?, Date?, SpentLimitBack.How?)])])
    func pastADip(_ story: String, _ rows: [(hour: Int, minute: Int, used: Double?, resets: Date?, finds: SpentLimitBack.How?)]) {
        let readings = rows.map { Self.week(Record.moment(26, $0.hour, $0.minute), $0.used, $0.resets) }
        for (k, row) in rows.enumerated() {
            #expect(SpentLimitBack.newest(in: readings[...k]) == (row.finds.map { [Self.back($0)] } ?? []), "the reading of \(row.hour):\(row.minute)")
        }
    }

    /// The reset of the week in the two tests above, Wed 26 Nov 21:00, and the one after it.
    static let until = Record.moment(26, 21, 0), next = Record.moment(33, 21, 0)

    /// A reading of the week, or one that carries no limit where `used` is nil.
    static func week(_ at: Date, _ used: Double?, _ resets: Date?) -> Reading {
        Reading(account: AccountID("S"), at: at, limits: used.map { [Limit(kind: .week, used: Percent($0)!, resets: resets.map(ResetTime.init))] } ?? [])
    }

    static func back(_ how: SpentLimitBack.How) -> SpentLimitBack {
        SpentLimitBack(account: AccountID("S"), limit: .week, spentUntil: ResetTime(until), how: how)
    }

    /// Two of the record's events in words, said at the reading that found them, worked by hand: B's
    /// week back at its reset of Fri 14 Nov 13:00, said that afternoon, and A's week back by the
    /// banked reset before its reset of Wed 19 Nov 21:00, said on that Tuesday.
    @Test("The alert says the limit, how it came back, and its day")
    func sentence() {
        let friday = TimeWords(timeZone: Record.zone, now: Record.moment(14, 13, 15, 17))
        let week = SpentLimitBack(account: AccountID("B"), limit: .week, spentUntil: ResetTime(Record.moment(14, 13, 0)), how: .reset)
        #expect(week.sentence(account: "Work", words: friday) == "Work's week is back. It reset Fri 13:00.")
        let fable = SpentLimitBack(account: AccountID("B"), limit: Record.fable, spentUntil: ResetTime(Record.moment(14, 13, 0)), how: .reset)
        #expect(fable.sentence(account: "Work", words: friday) == "Work's Fable week is back. It reset Fri 13:00.")
        let tuesday = TimeWords(timeZone: Record.zone, now: Record.moment(18, 9, 0))
        let banked = SpentLimitBack(account: AccountID("A"), limit: .week, spentUntil: ResetTime(Record.moment(19, 21, 0)), how: .banked)
        #expect(banked.sentence(account: "Personal", words: tuesday)
            == "Personal's week is back early. A banked reset gave its points back before Wed 21:00.")
    }
}
