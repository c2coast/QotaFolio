import Foundation
import Kit
import Testing

/// The words of a projection: a row's figures and whether it fits, how a launch is said, and what the figures stand on.
/// The world is `FitWorld.work()` unless a test says another: a point is $30 of Opus, and an Opus agent at high is $3,
/// so ten agents take one point.
@Suite("A launch's projection, in words")
struct FitTextTests {
    /// Work with its newest reading in another week, at this percent, which leaves its price as it was.
    static func work(at used: Double, resets: Int? = FitWorld.saturday) -> FitWorld {
        var world = FitWorld.work()
        world.readings[0].append(SentReading(account: AccountID("Work"), at: FitWorld.time(-1), limits: [
            .init(kind: .week, used: used, resets: resets.map(FitWorld.time)),
        ]))
        return world
    }

    @Test(arguments: [
        // 0.3 of a point and 0.9, which round to none, then 0.4 and 1.2.
        ("3 opus high", "Weekly, takes under 1%, and rarely more."),
        ("4 opus high", "Weekly, takes under 1%, rarely more than 1%."),
        ("9 opus high", "Weekly, takes under 1%, rarely more than 3%."),
        ("10 opus high", "Weekly, takes about 1%, rarely more than 3%."),
        ("15 opus high", "Weekly, takes about 2%, rarely more than 5%."),
    ])
    func `a figure is a whole percent, or under one`(launch: String, says: String) throws {
        #expect(try FitWorld.work().rows("Work", launch)[0].hasPrefix(says))
    }

    /// 50 agents take 5 points, and 15 at the higher figure.
    @Test(arguments: [
        (85.0, "15% is left until Sat 09:00, so it fits."),
        (86, "14% is left until Sat 09:00, so it likely fits."),
        (95, "5% is left until Sat 09:00, so it likely fits."),
        (96, "4% is left until Sat 09:00, so it does not fit before then."),
        (100, "0% is left until Sat 09:00, so it does not fit before then."),
    ])
    func `a launch fits by the higher figure, likely by the likely one, or not`(used: Double, says: String) throws {
        #expect(try Self.work(at: used).rows("Work", "50 opus high") == ["Weekly, takes about 5%, rarely more than 15%. " + says])
    }

    @Test func `a limit that names no reset, and one that has reset since it was read`() throws {
        #expect(try Self.work(at: 0, resets: nil).rows("Work", "50 opus high")[0].hasSuffix("15%. 100% is left, so it fits."))
        #expect(try Self.work(at: 100, resets: nil).rows("Work", "50 opus high")[0].hasSuffix("15%. 0% is left, so it does not fit."))
        #expect(try Self.work(at: 100, resets: 0).rows("Work", "50 opus high")[0].hasSuffix("15%. 100% is left since it reset Wed 12:00, so it fits."))
    }

    /// 1,100 agents take 110 points, which no week holds.
    @Test func `a launch larger than the whole limit does not fit after the reset either`() throws {
        #expect(try FitWorld.work().rows("Work", "1100 opus high")
            == ["Weekly, takes about 110%, rarely more than 330%. 81% is left until Fri 13:00, so it does not fit."])
    }

    @Test func `an account never read says that neither what is left nor what the launch takes is known, and only Claude's are listed`() throws {
        var world = FitWorld.work()
        world.add("New", resets: FitWorld.sunday, [])
        world.add("Chat", resets: FitWorld.sunday, provider: .openai, [.init(-5, 10)])
        #expect(try world.rows("New", "10 opus high") == [
            "Weekly, what is left has not been read.",
            "What this launch takes here is not known yet: too little Opus work is on record on this account, and the figure comes as Claude Code does more of it here.",
        ])
        #expect(try !world.text("10 opus high").contains("Chat"))
    }

    @Test func `a failed asking and a lost sign-in are said as the usage text says them`() throws {
        var world = FitWorld()
        world.add("Work", resets: FitWorld.friday, status: .needsSignIn(failedRevision: nil), [.init(-60, 19)])
        world.askings = [Asking(account: AccountID("Work"), at: FitWorld.now, trigger: .scheduled, took: .seconds(1), outcome: .noReading(.rateLimited))]
        #expect(try world.rows("Work", "1 opus high") == [
            "Weekly, 81% is left until Fri 13:00.",
            "No reading at Wed 12:00. The provider asked the app to slow down.",
            "The account needs a new sign-in.",
        ])
    }

    // MARK: - The launch

    @Test(arguments: [
        ("6 opus high 60", "6 Opus agents at high, 60 minutes each"),
        ("1 opus xhigh 1", "1 Opus agent at xhigh, 1 minute"),
        ("1 opus xhigh 4 opus high 1 sonnet medium", "1 Opus agent at xhigh, 4 Opus agents at high and 1 Sonnet agent at medium"),
        ("6 opus high 60 1 haiku low 5", "6 Opus agents at high, 60 minutes each, and 1 Haiku agent at low, 5 minutes"),
    ])
    func `the launch is said in the first line`(launch: String, said: String) throws {
        #expect(try FitWorld.work().text(launch).hasPrefix("QotaFolio's projection at Wed 3 Dec 12:00 (Europe/London) for \(said). Each percent"))
    }

    /// One agent of $3 beside 1,000 of the same is a tenth of a percent of the launch.
    @Test func `a group's share of the launch, for one agent first and for a share under one`() throws {
        #expect(try FitWorld.work().shares("1 opus high 1 opus high")
            == "Of what the launch takes of Work's week, 1 Opus agent at high is 50% and 1 Opus agent at high 50%.")
        #expect(try FitWorld.work().shares("1000 opus high 1 opus high")
            == "Of what the launch takes of Work's week, 1000 Opus agents at high are 100% and 1 Opus agent at high under 1%.")
    }

    /// Four Haiku agents are too few, and the ten Opus agents are projected alone.
    @Test func `a group with no figure is left out, and a sentence says why`() throws {
        var world = FitWorld.work()
        world.ran(4, "claude-haiku-5-5", "low", minutes: 2, dollars: 1)
        #expect(try world.rows("Work", "10 opus high 1 haiku low") == ["Weekly, takes about 1%, rarely more than 3%. 81% is left until Fri 13:00, so it fits."])
        #expect(try world.ending("10 opus high 1 haiku low")[0] == "1 Haiku agent at low is not in these figures: fewer than five Haiku agents are on record.")
        #expect(try world.ending("10 opus high 2 haiku low 20")[0]
            == "2 Haiku agents at low are not in these figures: fewer than five Haiku agents that ran 10 minutes or more are on record.")
    }

    /// The record holds 50 Opus agents of eight minutes, and no Haiku. Two groups that miss the same thing say it once.
    @Test func `when no group has a figure, the sentence names what is missing and not the whole record`() throws {
        #expect(try FitWorld.work().ending("1 haiku low 6 haiku high").first
            == "What this launch takes is not known yet: fewer than five Haiku agents are on record, and the record fills as Claude Code works.")
        #expect(try FitWorld.work().ending("6 opus high 60").first
            == "What this launch takes is not known yet: fewer than five Opus agents that ran 30 minutes or more are on record, and the record fills as Claude Code works.")
    }

    /// Opus has a price, $60 over 2 points. Fable's limit rose once, so no piece of it is whole, and Fable's agents have
    /// dollars and no price. The Opus agents alone would say too little of the launch.
    @Test func `when no account has a price for every group, the launch is not known yet, and each row says what is left`() throws {
        var world = FitWorld()
        world.add("Work", resets: FitWorld.friday, [.init(-200, 10, fable: 20), .init(-150, 11, fable: 21), .init(-100, 13, fable: 21), .init(-50, 13, fable: 21)])
        world.spend(1, at: -210, on: FitWorld.friday)
        world.spend(60, at: -120, on: FitWorld.friday)
        world.ran(5, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        world.ran(5, "claude-fable-5-2", "high", minutes: 8, dollars: 7)
        #expect(try world.rows("Work", "10 opus high 3 fable high") == [
            "Weekly, 87% is left until Fri 13:00.",
            "Fable, 79% is left until Fri 13:00.",
        ])
        let ending = [
            "What this launch takes is not known yet: no account above has enough Fable work on record, and the record fills as Claude Code works.",
            "Which account this session runs on is not known.",
        ]
        #expect(try world.ending("10 opus high 3 fable high") == ending)
        // An account that nothing ran on lacks both prices, and Opus still has one.
        world.add("Idle", resets: FitWorld.sunday, [.init(-5, 0, fable: 0)])
        #expect(try world.ending("10 opus high 3 fable high") == ending)
    }

    /// Work has a price of Opus alone, as above. On Side, $60 of Fable over 4 points of Fable's own limit, which are 2 of
    /// the week, are a price of Fable alone: the week rose by nothing else.
    @Test func `when each model has a price on another account, the sentence says that no one account has them all`() throws {
        var world = FitWorld()
        world.add("Work", resets: FitWorld.friday, [.init(-200, 10, fable: 20), .init(-150, 11, fable: 21), .init(-100, 13, fable: 21), .init(-50, 13, fable: 21)])
        world.spend(1, at: -210, on: FitWorld.friday)
        world.spend(60, at: -130, on: FitWorld.friday)
        world.add("Side", resets: FitWorld.saturday, [.init(-200, 10, fable: 20), .init(-150, 11, fable: 22), .init(-100, 13, fable: 26), .init(-50, 13, fable: 26)])
        world.spend(60, at: -130, on: FitWorld.saturday, "claude-fable-5-2")
        world.ran(5, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        world.ran(5, "claude-fable-5-2", "high", minutes: 8, dollars: 7)
        #expect(try world.ending("10 opus high 3 fable high").first
            == "What this launch takes is not known yet: no one account above has enough work of every model in it on record, and the record fills as Claude Code works.")
        #expect(try world.rows("Side", "3 fable high").count == 2)
    }

    // MARK: - What the figures stand on

    static func source(_ stands: String) -> String {
        "The figures come from this person's own record of work: the \(stands), at the rate each account has lately counted such work."
            + " Where chat or other use outside Claude Code on this Mac is mixed closely with the work, the figures run high."
            + " The higher figure is three times the likely one. This session's own turns come on top."
    }

    @Test func `each average is said once, with the fallback and the length`() throws {
        var world = FitWorld.work()
        world.ran(4, "claude-opus-5-5", "max", minutes: 0.2, dollars: 15)
        #expect(try world.ending("2 opus high 3 opus high")[0] == Self.source("average of the latest 50 Opus agents at high (about 8 min each)"))
        #expect(try world.ending("2 opus high 3 opus max")[0] == Self.source("averages of the latest 50 Opus agents at high (about 8 min each)"
            + " and the latest 50 Opus agents at any effort (about 8 min each), as fewer than five at max are on record"))
        #expect(try world.ending("2 opus max 5")[0]
            == Self.source("average of the latest 50 Opus agents at any effort that ran 2.5 minutes or more, as fewer than five at max ran that long"))
        world.ran(1, "claude-opus-5-5", "max", minutes: 0.2, dollars: 15)
        #expect(try world.ending("2 opus max")[0] == Self.source("average of the latest 5 Opus agents at max (under 1 min each)"))
    }

    /// The other tests of the source name no Sonnet, and hold its whole text without the sentence.
    @Test func `a launch that names Sonnet says how its rate is taken`() throws {
        var world = FitWorld.work()
        world.ran(5, "claude-sonnet-5-5", "high", minutes: 8, dollars: 3)
        #expect(try world.ending("1 opus high 1 sonnet high")[0].contains(" counted such work."
            + " Where Sonnet and Opus share a limit they share one rate, with Sonnet's work counted at a fixed ratio to Opus's"
            + " that is not learned from this record. Where chat "))
    }

    /// The sentence stands only where a listed account shows a Session row. A hidden account's session shows none.
    @Test func `beside a Session row, the source says what that limit is`() throws {
        let says = "A Session row is the provider's short limit of a few hours, and an account without one reports no such limit."
        let source = Self.source("average of the latest 50 Opus agents at high (about 8 min each)")
        var world = FitWorld.work()
        world.add("Old", resets: FitWorld.sunday, hidden: true, [.init(-5, 10, session: (0, nil))])
        #expect(try world.ending("10 opus high")[0] == source)
        world.add("Side", resets: FitWorld.saturday, [.init(-5, 10, session: (0, nil))])
        #expect(try world.ending("10 opus high")[0] == source + " " + says)
    }

    @Test func `no text says a dollar`() throws {
        #expect(try !FitWorld.work().text("100 opus high 10 fable high").contains("$"))
    }
}
