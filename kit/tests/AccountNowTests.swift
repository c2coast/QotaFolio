import Foundation
import Kit
import Testing

/// What the app says of one account at one moment, on the frozen record in UTC. The verdicts are
/// `MomentsTests`' and the page's, the numbers the record's.
@Suite("The account now")
struct AccountNowTests {
    /// The account of the record at a moment, from its readings, or from those up to `last` alone.
    static func now(_ account: Int, at moment: Date, upTo last: Date = .distantFuture, twelveHour: Bool = false) -> AccountNow {
        AccountNow(Record.signedIn[account], readings: Record.sent[account].filter { $0.at <= last }, asked: nil,
                   words: TimeWords(timeZone: Record.zone, twelveHour: twelveHour, now: moment))
    }

    static func at(_ name: String) -> Date { Date(timeIntervalSince1970: Record.moments[name]!.at) }

    static func read(_ row: AccountNow.Row) throws -> AccountNow.Row.Read {
        guard case .read(let read) = row.state else { throw Unread(row: row.title) }
        return read
    }

    struct Unread: Error { let row: String }

    /// A, Tue 18 Nov 23:45. The poll of 23:42 reads the week at 15 and Fable at 12; the week runs out
    /// around Wed 19:15 and Fable is inside one step (`MomentsTests`), a silent verdict, which its
    /// row does not say. Both reset Wed 19 Nov 21:00.
    @Test("After a banked reset: each limit's reading, its reset with its day, and its verdict")
    func afterBankedReset() throws {
        let now = Self.now(0, at: Self.at("after-banked-reset")), read = try #require(now.reading)
        #expect(read.words == "Tue 23:42")
        #expect(read.rows.map(\.title) == ["Weekly", "Fable"])
        let week = try Self.read(read.rows[0]), fable = try Self.read(read.rows[1])
        #expect([week.percent, week.resets, week.verdict] == ["15%", "resets Wed 21:00", "runs out around Wed 19:15"])
        #expect([fable.percent, fable.resets, fable.verdict] == ["12%", "resets Wed 21:00", nil])
        #expect(week.level == .plenty)
        #expect(read.rows[0].spoken == "Weekly, 15% used, resets Wed 21:00, runs out around Wed 19:15.")
        #expect(read.week.sentences.forecast == "At the last three hours’ pace, the week reaches its limit around Wed 19:15, 1h 45m before it resets.")
        #expect(read.week.sentences.record == "A full banked reset at Tue 20:13 gave back 98 points.")
        #expect(now.menuBar == AccountNow.MenuBar(fill: .init(limit: .week, left: 85, level: .plenty), text: "85% left this week", spoken: "85 percent left this week"))
    }

    /// B, Thu 20 Nov 13:40: the week has read 100 since Tue 13:56 and resets Fri 21 Nov 13:00, and
    /// Fable reads 20, which nothing can spend until the week resets.
    @Test("A spent week: the week is spent, the model's week waits on it, and the menu bar says when it is back")
    func spentWeek() throws {
        let now = Self.now(1, at: Self.at("spent-week")), read = try #require(now.reading)
        let week = try Self.read(read.rows[0]), fable = try Self.read(read.rows[1])
        #expect([week.percent, week.resets, week.verdict] == ["100%", "resets Fri 13:00", "spent"])
        #expect([fable.percent, fable.verdict] == ["20%", "waits on the week"])
        #expect(week.level == .nearlyGone)
        #expect(now.menuBar == AccountNow.MenuBar(fill: .init(limit: .week, left: 0, level: .nearlyGone), text: "week spent, back Fri 13:00",
                                                  spoken: "week spent, back Fri 13:00"))
    }

    /// A, Wed 19 Nov 09:20. The poll of 09:17 reads the week at 54 and Fable at 29. At 4.26 points an
    /// hour the week's 46 points left last 10.8 hours, so it runs out around Wed 20:05, before both
    /// reset at 21:00. Fable at 3.71 an hour lands near 72 at the reset and lasts, but nothing is
    /// spent after the week runs out, so its row names the week and no time. The sentence is the
    /// week's, as before.
    @Test("When the week runs out first, the model's week's row says so and gives no time")
    func weekRunsOutFirst() throws {
        let now = Self.now(0, at: Self.at("after-a-gap")), read = try #require(now.reading)
        let week = try Self.read(read.rows[0]), fable = try Self.read(read.rows[1])
        #expect(week.verdict == "runs out around Wed 20:00")
        #expect([fable.percent, fable.resets, fable.verdict] == ["29%", "resets Wed 21:00", "the week runs out first"])
        #expect(read.rows[1].spoken == "Fable, 29% used, resets Wed 21:00, the week runs out first.")
        #expect(read.week.sentences.forecast == "At the last three hours’ pace, the week reaches its limit around Wed 20:00, 1h 0m before it resets.")
    }

    /// A, Fri 14 Nov 00:35. The week at 98 runs out around 00:50, and Fable at 89 around 02:07, later:
    /// the week comes first. B, Fri 14 Nov 19:20: Fable at 73 runs out around 21:28, before the week
    /// at 23:26, so Fable keeps its own time.
    @Test("A model's week that runs out after the week names the week; one that runs out before keeps its time")
    func modelWeekAfterOrBefore() throws {
        let after = try Self.read(#require(Self.now(0, at: Self.at("out-in-15-minutes")).reading).rows[1])
        #expect(after.verdict == "the week runs out first")
        let before = try Self.read(#require(Self.now(1, at: Self.at("fable-near-its-limit")).reading).rows[1])
        #expect(before.verdict == "runs out around Fri 21:30")
    }

    /// A line's note is the header's, and without one the run-out time of the card's first limit, the week. On
    /// the record: A at Tue 18 Nov 23:45 runs out around 19:15, at Fri 14 Nov 00:35 around 00:50, whose nearest
    /// quarter is 00:45, and at Wed 19 Nov 21:02 has a new week at zero, which is silent. B at Thu 20 Nov 13:40 has
    /// a spent week, back Fri 13:00, and at Fri 14 Nov 19:20 its week runs out at 23:26, though Fable, its second
    /// row, runs out first, at 21:28. On a 12-hour clock the time is that clock's.
    @Test("A line's note: the header's, else when the first limit runs out, else nothing", arguments: [
        (0, "after-banked-reset", false, "runs out Wed 19:15"), (0, "after-banked-reset", true, "runs out Wed 7:15 PM"),
        (0, "after-a-gap", false, "runs out Wed 20:00"), (0, "out-in-15-minutes", false, "runs out Fri 00:45"),
        (1, "fable-near-its-limit", false, "runs out Fri 23:30"), (1, "spent-week", false, "Back at Fri 13:00"),
        (0, "new-week-at-zero", false, nil),
    ] as [(Int, String, Bool, String?)])
    func lineNote(account: Int, moment: String, twelveHour: Bool, note: String?) {
        #expect(Self.now(account, at: Self.at(moment), twelveHour: twelveHour).lineNote == note.map(AccountNow.Note.warning))
    }

    /// The made-up account's week lasts with about 34% left (`HandAccount`), which a line does not say, and its
    /// last-known numbers are said by their time. A, with its reading of Tue 18 Nov 23:42 the last and an asking
    /// at 23:44 that brought none, says how old its numbers are, and not the run-out time they gave.
    @Test("On a line, a limit that lasts says nothing, and last-known numbers say their time before any verdict")
    func lineNoteOfOldNumbers() {
        #expect(HandAccount.now().lineNote == nil)
        #expect(HandAccount.now(HandAccount.signedOut).lineNote == .readAt("As of Wed 12:00"))
        #expect(HandAccount.now(HandAccount.signedIn, []).lineNote == nil)
        let moment = Self.at("after-banked-reset"), account = Record.signedIn[0]
        let asked = Asking(account: account.id, at: moment.addingTimeInterval(-60), trigger: .scheduled, took: .seconds(1), outcome: .noReading(.unavailable))
        let old = AccountNow(account, readings: Record.sent[0].filter { $0.at <= moment }, asked: asked, words: TimeWords(timeZone: Record.zone, now: moment))
        #expect(old.lineNote == .readAt("As of Tue 23:42"))
    }

    /// By hand: the week is the bar a person expects, so a line that shows it, spent or not, has no word. With no
    /// week the first row is the model's week, else the session, and once the session's reset has passed at 14:00 its
    /// empty bar is still the session's.
    @Test("A line whose bar is the week has no word, and an account with no week names the limit it shows")
    func lineWord() {
        func word(_ limits: [SentReading.Limit], at now: Date = HandAccount.date(3, 12, 10)) -> String? {
            HandAccount.now(HandAccount.signedIn, [HandAccount.reading(limits)], at: now).lineWord
        }
        let fable = SentReading.Limit(kind: .modelWeek("Fable"), used: 20, resets: HandAccount.date(5, 13, 0))
        #expect(word([HandAccount.session(20), HandAccount.week(47)]) == nil)
        #expect(word([HandAccount.session(20), HandAccount.week(100)]) == nil)
        #expect(word([HandAccount.session(100), HandAccount.week(47)]) == "Session")
        #expect(word([HandAccount.session(20), fable]) == "Fable")
        #expect(word([HandAccount.session(20)]) == "Session")
        #expect(word([HandAccount.session(20)], at: HandAccount.date(3, 14, 30)) == "Session")
        #expect(word([]) == nil)
    }

    /// The first row alone speaks on a line: once the week's run-out time has passed with nothing read since, or
    /// its reset has, the line says nothing of it.
    @Test("A run-out time or a week that has passed is not said on a line")
    func staleLineNote() {
        #expect(Self.now(0, at: Record.moment(19, 19, 30), upTo: Self.at("after-banked-reset")).lineNote == nil)
        #expect(Self.now(0, at: Record.moment(26, 21, 5)).lineNote == nil)
    }

    /// A, Wed 19 Nov 21:02: the week reset at 21:00 and resets again Wed 26 Nov 21:00, seven days on.
    /// No use yet is silent: the row says nothing of it, and the sentence does.
    @Test("A reset seven days away says its date")
    func resetAWeekAway() throws {
        let now = Self.now(0, at: Self.at("new-week-at-zero")), read = try #require(now.reading)
        let week = try Self.read(read.rows[0])
        #expect([week.percent, week.resets, week.verdict] == ["0%", "resets Wed 26 Nov 21:00", nil])
        #expect(read.week.sentences.forecast == "No use yet this week. It resets Wed 26 Nov 21:00.")
        #expect(Self.now(0, at: Self.at("new-week-at-zero"), twelveHour: true).menuBar.text == "100% left this week")
    }

    /// A's last reading is Fri 21 Nov 14:28, with the week spent until Wed 26 Nov 21:00. At 20:55 that
    /// Wednesday the forecast still holds; at 21:05 the week has reset and nothing has been read.
    @Test("A moment after the week's reset, with no newer reading, says no forecast")
    func staleAfterReset() throws {
        let before = try #require(Self.now(0, at: Record.moment(26, 20, 55)).reading)
        #expect(try Self.read(before.rows[0]).verdict == "spent")
        #expect(before.week.picture != nil)
        #expect(before.week.sentences.forecast == "Spent. Back Wed 21:00. Fable reads 99% and waits on the week.")

        let now = Self.now(0, at: Record.moment(26, 21, 5)), after = try #require(now.reading)
        let reset = ResetTime(Record.moment(26, 21, 0))
        #expect(after.rows.map(\.state) == [.reset(at: reset, words: "reset Wed 21:00"), .reset(at: reset, words: "reset Wed 21:00")])
        #expect(after.rows[0].spoken == "Weekly, reset Wed 21:00, not read since.")
        #expect(after.week.picture == nil)
        #expect(after.week.sentences.forecast == "The week reset Wed 21:00, and has not been read since.")
        #expect(after.week.sentences.record == nil)
        #expect(now.menuBar == AccountNow.MenuBar(fill: .init(limit: .week, left: 100, level: .plenty), text: "week reset Wed 21:00",
                                                    spoken: "week reset Wed 21:00, not read since"))
        #expect(after.words == "Fri 14:28")
    }

    /// A, the record up to the poll of Tue 18 Nov 23:42, said Wed 19 Nov at 19:30: the week was to
    /// run out around 19:15, and nothing was read after 23:42. Its row gives no verdict, and the
    /// sentence says no forecast; the record's sentence still holds.
    @Test("A run-out time that has passed with no newer reading is not said")
    func staleRunOut() throws {
        let read = try #require(Self.now(0, at: Record.moment(19, 19, 30), upTo: Self.at("after-banked-reset")).reading)
        let week = try Self.read(read.rows[0])
        #expect([week.percent, week.verdict] == ["15%", nil])
        #expect(read.rows[0].spoken == "Weekly, 15% used, resets Wed 21:00.")
        #expect(read.week.sentences.forecast == "Nothing has been read since Tue 23:42, so there is no forecast.")
        #expect(read.week.sentences.record == "A full banked reset at Tue 20:13 gave back 98 points.")
    }

    /// A, the record up to the poll of Thu 13 Nov 11:10: Fable was to run out around Sun 11:15 and
    /// the week around Mon 12:15. Said Sun 16 Nov at 12:00, Fable's time has passed, and the
    /// sentence keeps the week's alone; said Mon 17 Nov at 13:00, neither is said.
    @Test("A model's week's run-out time that has passed leaves the week's")
    func staleModelRunOut() throws {
        let last = Date(timeIntervalSince1970: 1_763_032_253)
        let sunday = try #require(Self.now(0, at: Record.moment(16, 12, 0), upTo: last).reading)
        #expect(try Self.read(sunday.rows[1]).verdict == nil)
        #expect(try Self.read(sunday.rows[0]).verdict == "runs out around Mon 12:15")
        #expect(sunday.week.sentences.forecast == "At the last three hours’ pace, the week reaches its limit around Mon 12:15, 2d 8h before it resets.")
        let monday = try #require(Self.now(0, at: Record.moment(17, 13, 0), upTo: last).reading)
        #expect(try monday.rows.map { try Self.read($0).verdict } == [nil, nil])
        #expect(monday.week.sentences.forecast == "Nothing has been read since Thu 11:10, so there is no forecast.")
    }

    /// A made-up account with a five-hour window, read Wed 3 Dec 2025 at 12:00: the session at 38,
    /// resetting Wed 14:00, and the week at 47, resetting Fri 13:00. The session gets its reading
    /// and its reset, and no forecast. The menu bar shows the week, with the session beside it.
    @Test("A five-hour row has its reading and its reset with its day, and no verdict")
    func fiveHour() throws {
        let now = HandAccount.now(HandAccount.signedIn, [HandAccount.reading([HandAccount.session(38), HandAccount.week(47)])], at: HandAccount.read)
        let read = try #require(now.reading)
        #expect(read.rows.map(\.title) == ["Weekly", "Session"])
        let row = try Self.read(read.rows[1])
        #expect([row.percent, row.resets] == ["38%", "resets Wed 14:00"])
        #expect(row.verdict == nil)
        #expect(read.rows[1].spoken == "Session, 38% used, resets Wed 14:00.")
        #expect(now.menuBar.text == "53% left this week, 62% this session")
        #expect(now.menuBar.spoken == "53 percent left this week, 62 percent this session")
    }

    /// A made-up account with a limit of thirty days and one of five hours on one model, read Wed 3
    /// Dec 2025 at 12:00. The row and the alert name each by its length in the same words.
    @Test("A limit of another length is named by its length, on the row and in the alert")
    func otherLength() throws {
        let month = Limit.Kind(model: nil, period: .other(seconds: 30 * 86400))
        let hours = Limit.Kind(model: "Codex", period: .other(seconds: 5 * 3600))
        let read = try #require(HandAccount.now(HandAccount.signedIn, [HandAccount.reading([
            .init(kind: month, used: 20, resets: HandAccount.date(20, 0, 0)),
            .init(kind: hours, used: 10, resets: nil),
        ])], at: HandAccount.read).reading)
        #expect(read.rows.map(\.title) == ["30 days", "Codex, 5 hours"])
        let back = SpentLimitBack(account: AccountID("O"), limit: month, spentUntil: ResetTime(HandAccount.read), how: .reset)
        #expect(back.sentence(account: "Work", words: HandAccount.words(at: HandAccount.read)) == "Work's limit of 30 days is back. It reset Wed 12:00.")
    }

    /// Two made-up accounts read Wed 3 Dec 2025 at 12:00: one whose week came with no reset, as
    /// Venture's does in the `states` recording, and one with a session alone. Neither has a week to
    /// draw, and each says why.
    @Test("With no week to draw, the week says why")
    func noWeek() throws {
        let session = HandAccount.session(71)
        let unreset = try #require(HandAccount.now(HandAccount.signedIn, [HandAccount.reading([session, HandAccount.week(62, resets: nil)])]).reading)
        #expect(unreset.week.picture == nil)
        #expect(unreset.week.sentences.forecast == "The provider gave no reset for the week, so there is no week to draw.")
        #expect(unreset.week.sentences.record == nil)
        #expect(try Self.read(unreset.rows[0]).resets == nil)
        let sessionOnly = try #require(HandAccount.now(HandAccount.signedIn, [HandAccount.reading([session])]).reading)
        #expect(sessionOnly.week.picture == nil)
        #expect(sessionOnly.week.sentences.forecast == "This account has no weekly limit, so there is no week to draw.")
    }

    @Test("Before the first reading there are no numbers, and the account waits for them")
    func beforeTheFirstReading() {
        let now = Self.now(0, at: Record.moment(12, 14, 0))
        #expect(now.standing == .waiting)
        #expect(now.reading == nil && now.plan == nil && now.spend == nil)
    }

    /// The account now runs the Engine on the week in force and the poll before it. At every poll
    /// of the record, its verdicts and sentences are the whole history's.
    @Test("On this week and the poll before it, every poll says what the whole history says", arguments: [0, 1])
    func lastWeekIsTheWhole(account: Int) throws {
        let whole = [Record.a, Record.b][account]
        for poll in whole.polls {
            let words = TimeWords(timeZone: Record.zone, now: poll.reading.at)
            let week = try #require(Self.now(account, at: poll.reading.at).reading).week
            let picture = try #require(whole.picture(at: poll.reading.at))
            #expect(week.sentences == picture.sentences(in: words), "\(Record.minute(poll.reading.at))")
            #expect(week.picture?.verdicts == picture.verdicts, "\(Record.minute(poll.reading.at))")
            #expect(week.picture?.points == picture.points, "\(Record.minute(poll.reading.at))")
        }
    }
}
