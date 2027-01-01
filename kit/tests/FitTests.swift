import Foundation
import Kit
import Testing

/// A made-up record of work and its accounts, at Wed 3 Dec 2025 12:00 in London. Every time is in minutes from then, so a
/// poll at -350 was read at 06:10. Every expected value of the `Fit` tests is worked out by hand from these rows, or by
/// the prototype where a test says so.
struct FitWorld {
    static let now = Date(timeIntervalSince1970: 1_764_763_200)
    /// Fri 5 Dec 13:00, Sat 6 Dec 09:00 and Sun 7 Dec 10:00.
    static let friday = 49 * 60, saturday = 69 * 60, sunday = 94 * 60

    static func time(_ minutes: Int) -> Date { now.addingTimeInterval(Double(minutes) * 60) }

    /// The moment the text is asked for.
    var now = FitWorld.now
    var accounts: [Account] = []
    var hidden: [Account] = []
    var readings: [[SentReading]] = []
    var spend: [SpentMinute] = []
    var runs: [AgentRun] = []
    var askings: [Asking] = []

    /// One poll: its minute, the week's percent, Fable's when the account has that limit, the session's, and the credits used.
    struct Poll {
        let at: Int, week: Double, fable: Double?, session: (used: Double, resets: Int?)?, credits: Double?
        init(_ at: Int, _ week: Double, fable: Double? = nil, session: (Double, Int?)? = nil, credits: Double? = nil, resets: Int? = nil) {
            (self.at, self.week, self.fable, self.credits, self.resets) = (at, week, fable, credits, resets)
            self.session = session.map { (used: $0.0, resets: $0.1) }
        }
        /// The week's reset, when it is not the account's present one.
        let resets: Int?
    }

    mutating func add(_ name: String, resets: Int, provider: Provider = .anthropic, status: Account.Status = .connected, hidden isHidden: Bool = false, _ polls: [Poll]) {
        let account = Account(id: AccountID(name), provider: provider, name: name, order: 0, status: status, identity: nil)
        if isHidden { hidden.append(account) } else { accounts.append(account) }
        guard !polls.isEmpty else { return }
        readings.append(polls.map { poll in
            let week = Self.time(poll.resets ?? resets)
            var limits = [SentReading.Limit(kind: .week, used: poll.week, resets: week)]
            if let fable = poll.fable { limits.append(.init(kind: .modelWeek("Fable"), used: fable, resets: week)) }
            if let session = poll.session {
                limits.append(.init(kind: Limit.Kind(model: nil, period: .session), used: session.used, resets: session.resets.map(Self.time)))
            }
            return SentReading(account: account.id, at: Self.time(poll.at), limits: limits, extraUsage: poll.credits.map {
                .init(isEnabled: true, monthlyLimit: nil, usedCredits: $0, utilization: nil, currency: nil)
            })
        })
    }

    mutating func spend(_ dollars: Double, at minute: Int, on week: Int, _ model: String = "claude-opus-5-5") {
        spend.append(SpentMinute(at: Self.time(minute), week: ResetTime(Self.time(week)), model: model, dollars: dollars))
    }

    /// Agents that ended one minute after another, each after those added before it.
    mutating func ran(_ count: Int, _ model: String, _ effort: String?, minutes: Double, dollars: Double) {
        for _ in 0..<count {
            let end = Self.time(-20_000 + runs.count)
            runs.append(AgentRun(agent: "a\(runs.count)", model: model, effort: effort, startedAt: end.addingTimeInterval(-minutes * 60), endedAt: end, dollars: dollars))
        }
    }

    func text(_ launch: String, week: SessionWeek? = .unknown) throws -> String {
        let record = WorkRecord(spend: spend.sorted { $0.at < $1.at }, runs: runs, readings: readings.map { $0.map(\.reading) })
        return FitText.text(try FanOut(words: [launch]), accounts, hidden: hidden, readings: readings, askings: askings, record: record,
                            words: TimeWords(timeZone: TimeZone(identifier: "Europe/London")!, now: now), sessionWeek: week)
    }

    /// The lines under an account's heading.
    func rows(_ name: String, _ launch: String) throws -> [String] {
        let blocks = try text(launch).components(separatedBy: "\n\n").map { $0.components(separatedBy: "\n") }
        return try #require(blocks.first { $0[0].hasPrefix(name + " (") }).dropFirst().map { String($0.dropFirst(2)) }
    }

    /// The last paragraph, and the one before it of a launch of several groups: each group's share.
    func ending(_ launch: String) throws -> [String] {
        try #require(try text(launch).components(separatedBy: "\n\n").last).components(separatedBy: "\n")
    }

    func shares(_ launch: String) throws -> String? {
        try text(launch).components(separatedBy: "\n\n").dropLast().last
    }

    static func week(_ minutes: Int) -> SessionWeek { .resets(ResetTime(time(minutes))) }

    /// The account Work, where a point costs $30 of Opus and $14 of Fable, and agents of $3 and $7.
    ///
    ///     minute    week  Fable   spent since the poll before
    ///     -400      10    20      $5 of Opus, where the record begins
    ///     -350      11    20
    ///     -300      13    20      $60 of Opus
    ///     -250      14    22      $14 of Fable
    ///     -200      16    26      $28 of Fable
    ///     -150      19    26      $90 of Opus
    ///     -100, -50, -10  the same
    ///
    /// The week's pieces hold 2, 1, 2 and 3 points, less Fable's 0, 1, 2 and 0: 5 points of other models for $150.
    /// Fable's one piece, from -250 to -200, holds 4 percent of its limit: 2 points for $28.
    static func work() -> FitWorld {
        var world = FitWorld()
        world.add("Work", resets: friday, [
            Poll(-400, 10, fable: 20), Poll(-350, 11, fable: 20), Poll(-300, 13, fable: 20), Poll(-250, 14, fable: 22), Poll(-200, 16, fable: 26),
            Poll(-150, 19, fable: 26), Poll(-100, 19, fable: 26), Poll(-50, 19, fable: 26), Poll(-10, 19, fable: 26),
        ])
        world.spend(5, at: -410, on: friday)
        world.spend(60, at: -320, on: friday)
        world.spend(14, at: -270, on: friday, "claude-fable-5-2")
        world.spend(28, at: -230, on: friday, "claude-fable-5-2")
        world.spend(50, at: -180, on: friday)
        world.spend(40, at: -170, on: friday)
        world.ran(50, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        world.ran(14, "claude-fable-5-2", "high", minutes: 7, dollars: 7)
        return world
    }
}

/// The whole text on whole worlds.
@Suite("A launch's projection, whole")
struct FitTests {
    static let closing = "This is a projection to plan with, and not a rule."
        + " The shares show where a better-fitting model, effort or brief would do the same work on less,"
        + " and a second call with that launch compares the two."

    /// 100 Opus agents take $300, 10 points. 10 Fable agents take $70, 5 points, which are 10 percent of Fable's limit.
    /// The prototype's `say.py`, given these rows, says the same: 15 and 45 of the week, 10 and 30 of Fable's limit, and
    /// shares of 67 and 33.
    @Test func `two prices on one account, with a row for the model's own limit`() throws {
        #expect(try FitWorld.work().text("100 opus high 10 fable high", week: FitWorld.week(FitWorld.friday)) == """
        QotaFolio's projection at Wed 3 Dec 12:00 (Europe/London) for 100 Opus agents at high and 10 Fable agents at high. Each percent is a share of that limit.

        Work (Claude), this session's account, read 10 min ago
          Weekly, takes about 15%, rarely more than 45%. 81% is left until Fri 13:00, so it fits.
          Fable, takes about 10%, rarely more than 30%. 74% is left until Fri 13:00, so it fits.

        Of what the launch takes of Work's week, 100 Opus agents at high are 67% and 10 Fable agents at high 33%.

        The figures come from this person's own record of work: the averages of the latest 50 Opus agents at high (about 8 min each) and the latest 14 Fable agents at high (about 7 min each), at the rate each account has lately counted such work. Where chat or other use outside Claude Code on this Mac is mixed closely with the work, the figures run high. The higher figure is three times the likely one. This session's own turns come on top.
        \(Self.closing)
        """)
    }

    /// Home's week rose 2 points on $120 of Opus, $60 a point, and its Fable limit never rose. So 100 Opus agents alone take 5
    /// points there, and with Fable agents beside them the launch has no figure. Work's figures and shares are those above.
    @Test func `the session's account comes first, and one that lacks a price has no figure and says why`() throws {
        var world = FitWorld.work()
        world.add("Home", resets: FitWorld.saturday, [.init(-200, 10, fable: 0), .init(-150, 11, fable: 0), .init(-100, 13, fable: 0), .init(-5, 13, fable: 0)])
        world.spend(120, at: -120, on: FitWorld.saturday)
        #expect(try world.text("100 opus high 10 fable high", week: FitWorld.week(FitWorld.saturday)) == """
        QotaFolio's projection at Wed 3 Dec 12:00 (Europe/London) for 100 Opus agents at high and 10 Fable agents at high. Each percent is a share of that limit.

        Home (Claude), this session's account, read 5 min ago
          Weekly, 87% is left until Sat 09:00.
          Fable, 100% is left until Sat 09:00.
          What this launch takes here is not known yet: too little Fable work is on record on this account, and the figure comes as Claude Code does more of it here.

        Work (Claude), read 10 min ago
          Weekly, takes about 15%, rarely more than 45%. 81% is left until Fri 13:00, so it fits.
          Fable, takes about 10%, rarely more than 30%. 74% is left until Fri 13:00, so it fits.

        Of what the launch takes of Work's week, 100 Opus agents at high are 67% and 10 Fable agents at high 33%.

        The figures come from this person's own record of work: the averages of the latest 50 Opus agents at high (about 8 min each) and the latest 14 Fable agents at high (about 7 min each), at the rate each account has lately counted such work. Where chat or other use outside Claude Code on this Mac is mixed closely with the work, the figures run high. The higher figure is three times the likely one. This session's own turns come on top.
        \(Self.closing)
        """)
        #expect(try world.rows("Home", "100 opus high") == ["Weekly, takes about 5%, rarely more than 15%. 87% is left until Sat 09:00, so it fits."])
    }

    @Test func `with no record at all, each row says what is left, and one sentence that nothing is known yet`() throws {
        var world = FitWorld()
        world.add("Work", resets: FitWorld.friday, [.init(-10, 19, fable: 26, session: (100, 120))])
        world.add("New", resets: FitWorld.friday, [])
        #expect(try world.text("1 fable high 6 opus high", week: FitWorld.week(FitWorld.friday)) == """
        QotaFolio's projection at Wed 3 Dec 12:00 (Europe/London) for 1 Fable agent at high and 6 Opus agents at high. Each percent is a share of that limit.

        Work (Claude), this session's account, read 10 min ago
          Weekly, 81% is left until Fri 13:00.
          Fable, 74% is left until Fri 13:00.
          Session, 0% is left until Wed 14:00.

        New (Claude), never read
          Weekly, what is left has not been read.

        What this launch takes is not known yet: fewer than five Fable agents are on record and fewer than five Opus agents are on record, and the record fills as Claude Code works.
        """)
    }

    @Test func `with no Claude account to list, one sentence says so`() throws {
        var world = FitWorld()
        world.add("Chat", resets: FitWorld.friday, provider: .openai, [.init(-10, 19)])
        world.add("Work", resets: FitWorld.friday, hidden: true, [.init(-10, 19)])
        #expect(try world.text("6 opus high") == "QotaFolio's projection at Wed 3 Dec 12:00 (Europe/London) for 6 Opus agents at high."
            + " No Claude account to show: none has been added, or every one is hidden in QotaFolio's Settings.")
    }

    /// The week of the session: none said, one that no account has, one that two have, and one a hidden account alone has.
    @Test func `the last lines say when the session's account is not known, or is hidden`() throws {
        var world = FitWorld.work()
        world.add("Twin", resets: FitWorld.sunday, [.init(-5, 10)])
        world.add("Triplet", resets: FitWorld.sunday, [.init(-5, 10)])
        world.add("Old", resets: FitWorld.saturday, hidden: true, [.init(-5, 10)])
        let unknown = ["Which account this session runs on is not known.", Self.closing]
        for week in [nil, .unknown, .noWeek, FitWorld.week(12), FitWorld.week(FitWorld.sunday)] {
            let text = try world.text("6 opus high", week: week)
            #expect(text.components(separatedBy: "\n").suffix(2) == unknown[...])
            #expect(text.contains("Weekly, takes under 1%, rarely more than 2%. 81% is left"))
            #expect(!text.contains("this session's account"))
        }
        let hidden = try world.text("6 opus high", week: FitWorld.week(FitWorld.saturday))
        #expect(hidden.components(separatedBy: "\n").suffix(2) == ["This session runs on an account that is hidden in QotaFolio's Settings.", Self.closing])
        #expect(!hidden.contains("Old"))
        #expect(!(try world.text("6 opus high", week: FitWorld.week(FitWorld.friday))).contains("This session runs on"))
    }
}
