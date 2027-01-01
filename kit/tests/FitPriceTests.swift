import Foundation
import Kit
import Testing

/// What an agent costs and what a point has lately taken, read off the figures of a launch. An Opus agent at high is
/// $3, so 100 of them take ten points at $30 a point.
@Suite("The figures of a projection")
struct FitPriceTests {
    /// One account that spends on Opus: its polls, and its spend by minute.
    static func world(_ polls: [FitWorld.Poll], _ spend: [(at: Int, dollars: Double)]) -> FitWorld {
        var world = FitWorld()
        world.add("Work", resets: FitWorld.friday, polls)
        for (at, dollars) in spend { world.spend(dollars, at: at, on: FitWorld.friday) }
        world.ran(5, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        return world
    }

    /// What 100 Opus agents at high are said to take of Work's week.
    static func takes(_ world: FitWorld) throws -> String {
        let row = try world.rows("Work", "100 opus high")[0]
        return String(row.prefix { $0 != "." })
    }

    static let atThirty = "Weekly, takes about 10%, rarely more than 30%"
    /// At $60 a point.
    static let atFive = "Weekly, takes about 5%, rarely more than 15%"

    // MARK: - An agent

    /// 46 at $3 and four at $15 are the latest 50 of the family, a mean of $3.96: 13.2 points, and 39.6. The older ten
    /// at $100 are past the fifty. With a fifth agent at max, max stands alone at $15.
    @Test func `four agents at the effort give way to the family at any effort, and five do not`() throws {
        var world = FitWorld.work()
        world.runs = []
        world.ran(10, "claude-opus-5-5", "high", minutes: 8, dollars: 100)
        world.ran(20, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        world.ran(26, "claude-opus-5-6", "medium", minutes: 8, dollars: 3)
        world.ran(4, "claude-opus-5-6", "max", minutes: 8, dollars: 15)
        #expect(try world.rows("Work", "100 opus max")[0].hasPrefix("Weekly, takes about 13%, rarely more than 40%."))
        world.ran(1, "claude-opus-5-5", "max", minutes: 8, dollars: 15)
        #expect(try world.rows("Work", "100 opus max")[0].hasPrefix("Weekly, takes about 50%, rarely more than 150%."))
    }

    /// Five agents ran 30 minutes or more, for $9 each. The 29 minutes and the 8 are too short.
    @Test func `a length keeps the agents that ran at least half as long`() throws {
        var world = FitWorld.work()
        world.ran(4, "claude-opus-5-5", "high", minutes: 45, dollars: 9)
        world.ran(1, "claude-opus-5-5", "high", minutes: 30, dollars: 9)
        world.ran(9, "claude-opus-5-5", "high", minutes: 29, dollars: 100)
        #expect(try world.rows("Work", "10 opus high 60")[0].hasPrefix("Weekly, takes about 3%, rarely more than 9%."))
        #expect(try world.ending("10 opus high 60")[0].contains("the average of the latest 5 Opus agents at high that ran 30 minutes or more,"))
    }

    // MARK: - A point

    /// The record begins at -330, inside the step that ends at -300, and $45 of work after the last rise has no rise yet.
    /// Between them are 4 points for $120. A walk over every pair would say $175 over 6 points.
    @Test func `a price runs from one rise to another, though the record begins and ends inside a step`() throws {
        let world = Self.world([.init(-400, 5), .init(-350, 11), .init(-300, 13), .init(-250, 15), .init(-200, 17), .init(-150, 17), .init(-100, 17)],
                               [(-330, 10), (-280, 60), (-230, 60), (-170, 45)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// The minute that starts at -251 has its middle before the poll at -250, and the one that starts at -250 after it.
    @Test func `a minute belongs to the pair of polls that holds its middle`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 13)], [(-360, 1), (-251, 60), (-250, 500)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// Back from the newest: 3 points for $90 and 2 for $60 are the five. The 4 points for $4 before them are past.
    @Test func `a price goes back five points and no further`() throws {
        let world = Self.world([.init(-350, 1), .init(-300, 2), .init(-250, 6), .init(-200, 8), .init(-150, 11), .init(-100, 11)],
                               [(-360, 1), (-280, 4), (-230, 60), (-180, 90)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// 16.4 - 13.4 and 13.4 - 11.4 add up to 4.999999999999998 in a Double. They are the five, for $150, and the 4 points
    /// for $4 before them are past. With those it would be $154 over 9 points, $17 a point.
    @Test func `five points that tenths add up to are five`() throws {
        let world = Self.world([.init(-350, 6.4), .init(-300, 7.4), .init(-250, 11.4), .init(-200, 13.4), .init(-150, 16.4), .init(-100, 16.4)],
                               [(-360, 1), (-280, 4), (-230, 60), (-180, 90)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// 2 points for $60, 4 points of chat, and 2 points for $60: 4 points of work for $120. With the chat it would be
    /// $60 over the newest 6 points, $10 a point.
    @Test func `chat between two stretches of work leaves the price as the work says`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 17), .init(-150, 19), .init(-100, 19)],
                               [(-360, 1), (-280, 60), (-180, 60)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// The same 4 points of chat, with spend in them that a later minute takes back: 0.1 + 0.2 - 0.3 is not zero in a Double.
    /// In the second world a poll at -215 stands between the two, so the last two polls hold the $0.3 that is taken back.
    @Test func `a piece whose spend evens out to nothing has no work`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 17), .init(-150, 19), .init(-100, 19)],
                               [(-360, 1), (-280, 60), (-230, 0.1), (-229, 0.2), (-228, -0.3), (-180, 60)])
        #expect(try Self.takes(world) == Self.atThirty)
        let split = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-215, 13), .init(-200, 17), .init(-150, 19), .init(-100, 19)],
                               [(-360, 1), (-280, 60), (-230, 0.1), (-229, 0.2), (-205, -0.3), (-180, 60)])
        #expect(try Self.takes(split) == Self.atThirty)
    }

    /// 2 points for $60, then 30 cents that move no tenth. Hours later a chat takes 4 points and ends the piece that holds
    /// them. The price is $60 over the 2. With the chat's piece it would be $60.30 over 6 points, $10 a point.
    @Test func `a chat hours after a session's last cents takes no part`() throws {
        let world = Self.world([.init(-400, 10), .init(-350, 11), .init(-300, 13), .init(-250, 13), .init(-200, 13), .init(-150, 13),
                                .init(-100, 13), .init(-50, 17), .init(-10, 17)],
                               [(-410, 1), (-330, 60), (-280, 0.3)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// Opus's work is 3 points for $90 and 2 for $60. Then a Fable lead works on, a point of the week, 2 percent of its own
    /// limit, for each $14. Under it a job of $12 on Opus runs before -200. The lead's rise at -150 ends the piece that holds
    /// the job, and the job's 0.4 of a point shows in the next. Opus's price is $150 over 5 points. With the job's dollars and
    /// not its points it would be $162 over 5, and 100 agents would take 9 points.
    @Test func `a small job whose rise shows in the next piece takes no part, with its dollars and its points`() throws {
        var world = Self.world([.init(-400, 10, fable: 20), .init(-350, 11, fable: 22), .init(-300, 14, fable: 22), .init(-250, 16, fable: 22),
                                .init(-200, 16, fable: 22), .init(-150, 17, fable: 24), .init(-100, 18.4, fable: 26)],
                               [(-410, 1), (-330, 90), (-280, 60), (-230, 12)])
        world.spend(14, at: -180, on: FitWorld.friday, "claude-fable-5-2")
        world.spend(14, at: -130, on: FitWorld.friday, "claude-fable-5-2")
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// Back from the newest: 3 points for $90, 6 of chat, and 2 for $60. The five that have work are the 3 and the 2, and
    /// the 4 points for $4 before them are past. With the chat it would be $90 over 9 points, $10 a point.
    @Test func `the five points reach back past chat to older work`() throws {
        let world = Self.world([.init(-350, 1), .init(-300, 2), .init(-250, 6), .init(-200, 8), .init(-150, 14), .init(-100, 17), .init(-50, 17)],
                               [(-360, 1), (-280, 4), (-230, 60), (-130, 90)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    @Test func `under two points there is no price`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 12), .init(-200, 12)], [(-360, 1), (-280, 30)])
        #expect(try world.rows("Work", "100 opus high") == ["Weekly, 88% is left until Fri 13:00."])
    }

    /// Spend that a later minute takes back leaves no price: 0.1 + 0.2 - 0.3 is not zero in a Double.
    @Test func `spend that evens out to nothing gives no price`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 13)], [(-360, 1), (-280, 0.1), (-279, 0.2), (-278, -0.3)])
        #expect(try world.rows("Work", "100 opus high") == ["Weekly, 87% is left until Fri 13:00."])
    }

    /// Eighty minutes with no poll hold 7 points and $999, and the rise after them, with $500, only starts the walk again.
    /// The whole pieces are 2 points for $60 and 3 for $90.
    @Test func `a gap of more than an hour breaks the walk, and the next rise starts it again`() throws {
        let world = Self.world([.init(-400, 10), .init(-350, 11), .init(-300, 13), .init(-220, 20), .init(-170, 21), .init(-120, 24), .init(-60, 24)],
                               [(-410, 1), (-320, 60), (-250, 999), (-190, 500), (-140, 90)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// The rise to 100 and the work after it, $700 in all, take no part. Before it are 5 points for $150.
    @Test func `work at 100 percent takes no part, and a spent account still says what a launch takes`() throws {
        let world = Self.world([.init(-300, 90), .init(-250, 91), .init(-200, 96), .init(-150, 100), .init(-100, 100), .init(-50, 100)],
                               [(-310, 1), (-220, 150), (-170, 200), (-120, 500)])
        #expect(try world.rows("Work", "100 opus high") == [Self.atThirty + ". 0% is left until Fri 13:00, so it does not fit before then."])
    }

    /// A banked reset at -200 takes the week from 13 to 3. The points on both sides of it count, and the fall does not:
    /// 2 points for $60, then 3 for $90.
    @Test func `a fall is no rise`() throws {
        let world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 3), .init(-150, 6), .init(-100, 6)],
                               [(-360, 1), (-280, 60), (-170, 90)])
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// The week resets at -100. Its first poll, at -90, reads zero, so the 2 points and $60 after it are whole. The
    /// $1,000 that a session posted at -80 for the old week is from after that week's reset. With the last poll of the
    /// old week more than an hour before, nothing is known to be whole.
    @Test(arguments: [(-120, "Weekly, takes about 10%, rarely more than 30%"), (-155, "Weekly, 98% is left until Fri 13:00")])
    func `a piece starts at a week's reset when the poll before it is no more than an hour older`(last: Int, says: String) throws {
        var world = Self.world([.init(last - 30, 40, resets: -100), .init(last, 41, resets: -100), .init(-90, 0), .init(-40, 2), .init(-10, 2)], [(-60, 60)])
        world.spend(1, at: last - 20, on: -100)
        world.spend(1000, at: -80, on: -100)
        #expect(try Self.takes(world) == says)
    }

    /// Four points. $50 of Opus and $50 of Sonnet, which count as $70 of Opus, are $30 a point of Opus. $120 of Sonnet alone
    /// count as $168, $42 a point. Sonnet's price is that over 1.4, $21.43 and $30. 100 agents of either are $300: 10 points
    /// of Opus and 14 of Sonnet, then 7.1 and 10.
    @Test(arguments: [
        (50.0, 50.0, atThirty, "Weekly, takes about 14%, rarely more than 42%"),
        (0, 120, "Weekly, takes about 7%, rarely more than 21%", atThirty),
    ])
    func `a dollar of Sonnet counts as 1.4 of Opus, beside Opus's work and alone`(opus: Double, sonnet: Double, ofOpus: String, ofSonnet: String) throws {
        var world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 15), .init(-200, 15)], [(-360, 1), (-280, opus)])
        world.spend(sonnet, at: -270, on: FitWorld.friday, "claude-sonnet-5-5")
        world.ran(5, "claude-sonnet-5-5", "high", minutes: 8, dollars: 3)
        #expect(try Self.takes(world) == ofOpus)
        #expect(try world.rows("Work", "100 sonnet high")[0].hasPrefix(ofSonnet + "."))
    }

    // MARK: - Use that leaves no work, beside the work

    /// The meter at 11.3 and then so many pieces of work on Opus, oldest first, a poll every 50 minutes, the last of them with no rise.
    static func worked(
        _ pieces: [(points: Double, dollars: Double)], week: Double = 11.3, from start: Int? = nil, resets: Int = FitWorld.friday
    ) -> FitWorld {
        let start = start ?? -50 * (pieces.count + 2)
        var world = FitWorld(), week = week
        var polls: [FitWorld.Poll] = [.init(start - 50, week - 1), .init(start, week)]
        world.spend(1, at: start - 60, on: resets)
        for (place, piece) in pieces.enumerated() {
            week += piece.points
            polls.append(.init(start + 50 * (place + 1), week))
            world.spend(piece.dollars, at: start + 50 * place + 20, on: resets)
        }
        polls.append(.init(start + 50 * (pieces.count + 1), week))
        world.add("Work", resets: resets, polls)
        world.ran(5, "claude-opus-5-5", "high", minutes: 8, dollars: 3)
        return world
    }

    /// 6 points for $180, then 4 for $40 and 2 for $10 while a session that is in no record runs beside the work. The newest two
    /// stretches are $10 and $5 a point, twice apart. The dearest is $30, and with it stand the 6 points.
    /// Over the newest five points it would be $50 over 6, and 100 agents would take 36.
    @Test func `use beside the work leaves the price as the work alone says`() throws {
        #expect(try Self.takes(Self.worked([(3, 90), (3, 90), (4, 40), (2, 10)])) == Self.atThirty)
    }

    /// A point was $60 and is $30. Three new points and the three before them are twice apart, and the dearest still stands: 100 agents
    /// take 5 points. With two more the newest five agree at $30, and they take 10.
    @Test(arguments: [(false, atFive), (true, atThirty)])
    func `a cheaper point is followed when five points of new work agree`(hasFive: Bool, says: String) throws {
        #expect(try Self.takes(Self.worked([(3, 180), (3, 180), (3, 90)] + (hasFive ? [(2, 60)] : []))) == says)
    }

    /// A point was $15 and is $30. The two new points are the dearest and agree, so 100 agents take 10 points. One alone is not
    /// enough, and the price stays $15: they take 20.
    @Test(arguments: [(1, "Weekly, takes about 20%, rarely more than 60%"), (2, atThirty)])
    func `a dearer point is followed after two points of new work`(new: Int, says: String) throws {
        #expect(try Self.takes(Self.worked([(3, 45), (3, 45)] + Array(repeating: (1, 30), count: new))) == says)
    }

    /// Every stretch is twice the next or more: $40, $20 and $10 a point. None says the price.
    @Test func `points of which no two agree give no price`() throws {
        #expect(try Self.worked([(1, 40), (1, 20), (1, 10)]).rows("Work", "100 opus high") == ["Weekly, 86% is left until Fri 13:00."])
    }

    /// Halves of a point at $10, $50, $50 and $10 a point are two points at $30. In the second world the newest 1.4 points are for $42, and
    /// the 0.6 before them for $18 are too few for a stretch of their own: 2 points for $60.
    @Test func `small rises are gathered into whole points`() throws {
        #expect(try Self.takes(Self.worked([(0.5, 5), (0.5, 25), (0.5, 25), (0.5, 5)])) == Self.atThirty)
        #expect(try Self.takes(Self.worked([(0.6, 18), (1.4, 42)])) == Self.atThirty)
    }

    /// 2 points at $30, then points at $10, $5 and $1 with more and more use beside them. Within thirty points the $30 is the dearest. When
    /// the newest hold thirty it is past, and the $10 is: 100 agents take 30 points.
    @Test(arguments: [(9.0, atThirty), (10, "Weekly, takes about 30%, rarely more than 90%")])
    func `the dearest is looked for over thirty points and no further`(newest: Double, says: String) throws {
        #expect(try Self.takes(Self.worked([(2, 60), (10, 100), (10, 50), (newest, newest)])) == says)
    }

    /// A steady $45 from poll to poll is a point and a half at $30, which a meter in whole percents shows as 1 and 2 in turn: $45 a
    /// point and $22.50. The newest five are $135, and 100 agents take 11.1 points. Read as scattered they would take 6.7, at $45.
    @Test func `the steps of a meter in whole percents are no sign of other use`() throws {
        let world = Self.worked([(1, 45), (2, 45), (1, 45), (2, 45), (1, 45), (2, 45)], week: 11)
        #expect(try Self.takes(world) == "Weekly, takes about 11%, rarely more than 33%")
    }

    /// The holiday began on 21 December 2026 at 19:00 UTC, 551,940 minutes after the world's moment, and ends on 4 January at 00:00 UTC, at
    /// 570,960. The work is all before it: 3 points, and 2 whose work ends 80 minutes before the last poll and whose rise shows 50 before it.
    /// $30 a point is $60 once the holiday has begun, and 100 agents take 5 points. $60 is $30 once it has ended, and they take 10.
    /// It is the moment of asking that says which, and not the last poll. In the last row the meter shows the 2 points after the end.
    @Test(arguments: [
        (551_940, 30.0, 10, 20, atFive), (570_960, 60, -10, -5, atFive),
        (570_960, 60, 10, 20, atThirty), (570_960, 60, -10, 20, atThirty), (570_960, 60, 60, 70, atThirty),
    ])
    func `a change that the provider has said is followed at once`(at: Int, price: Double, lastPoll: Int, asked: Int, says: String) throws {
        var world = Self.worked([(3, 3 * price), (2, 2 * price)], from: at + lastPoll - 150, resets: at + 3000)
        world.now = FitWorld.time(at + asked)
        #expect(try Self.takes(world) == says)
    }

    /// 2 points for $60, 1 for $500, 1 for $490 and 2 for $60, with $5 of credits used at first. Credits paid for work in the third and the
    /// fourth, so the price is $120 over 4 points. They did also when the poll between says no credits, and when the month turned and $3
    /// was used since. Where the amount stands, falls to zero or is never said, nothing says it: the dearest two are $990 over 2 points,
    /// $495, and 100 agents take 0.6 of a point.
    @Test(arguments: [
        (5.0, 8.0, 11.0, atThirty), (5, nil, 11, atThirty), (5, 3, 6, atThirty),
        (5, 5, 5, "Weekly, takes under 1%, rarely more than 2%"), (5, 0, 0, "Weekly, takes under 1%, rarely more than 2%"),
        (nil, nil, nil, "Weekly, takes under 1%, rarely more than 2%"),
    ] as [(Double?, Double?, Double?, String)])
    func `a piece in which credits paid for work takes no part`(first: Double?, third: Double?, fourth: Double?, says: String) throws {
        let world = Self.world([.init(-400, 10.3, credits: first), .init(-350, 11.3, credits: first), .init(-300, 13.3, credits: first),
                                .init(-250, 14.3, credits: third), .init(-200, 15.3, credits: fourth), .init(-150, 17.3, credits: fourth),
                                .init(-100, 17.3, credits: fourth)],
                               [(-410, 1), (-330, 60), (-280, 500), (-230, 490), (-180, 60)])
        #expect(try Self.takes(world) == says)
    }

    // MARK: - Whose dollars, and whose price

    @Test func `a local model's rows change nothing, whatever its name`() throws {
        let plain = try FitWorld.work().text("100 opus high 10 fable high 3 haiku low")
        var world = FitWorld.work()
        for minute in [-900, -390, -320, -230, -180, -20] {
            world.spend(700, at: minute, on: FitWorld.friday, "gemma-4-31b-heretic")
            world.spend(700, at: minute, on: FitWorld.friday, "opus")
        }
        world.ran(60, "gemma-4-31b-heretic", "high", minutes: 8, dollars: 90)
        world.ran(60, "opus", "high", minutes: 8, dollars: 90)
        world.ran(60, "haiku", "low", minutes: 8, dollars: 90)
        #expect(try world.text("100 opus high 10 fable high 3 haiku low") == plain)
    }

    /// Two Claude accounts on one reset get none of its dollars, a hidden one too. A third at $15 a point lends them no price.
    @Test func `a reset that two Claude accounts share gives its dollars to neither`() throws {
        let polls: [FitWorld.Poll] = [.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 13)]
        var world = Self.world(polls, [(-360, 1), (-280, 60)])
        #expect(try Self.takes(world) == Self.atThirty)
        world.add("Chat", resets: FitWorld.friday, provider: .openai, polls)
        #expect(try Self.takes(world) == Self.atThirty)
        world.add("Twin", resets: FitWorld.friday, hidden: true, polls)
        #expect(try Self.takes(world) == "Weekly, 87% is left until Fri 13:00")
        world.add("Home", resets: FitWorld.saturday, polls)
        world.spend(30, at: -280, on: FitWorld.saturday)
        #expect(try world.rows("Home", "100 opus high")[0].hasPrefix("Weekly, takes about 20%, rarely more than 60%."))
        #expect(try Self.takes(world) == "Weekly, 87% is left until Fri 13:00")
    }

    /// With no limit of Fable's own, $60 of Opus and $30 of Fable over 3 points are $30 a point for both.
    @Test func `an account with no limit of Fable's own counts Fable's work with Opus's, and has no row for it`() throws {
        var world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 14), .init(-200, 14)], [(-360, 1), (-280, 60)])
        world.spend(30, at: -270, on: FitWorld.friday, "claude-fable-5-2")
        world.ran(5, "claude-fable-5-2", "high", minutes: 8, dollars: 6)
        #expect(try world.rows("Work", "50 opus high 25 fable high") == [Self.atThirty + ". 86% is left until Fri 13:00, so it fits."])
    }

    /// The week rises 3 points on $90 of Opus, 4 on $28 of Fable, and 4 on $60 of Opus. Fable's limit rises 4 percent, 2
    /// points of the week, in each of the last two.
    /// - Opus: the 3 points, and 4 less Fable's 2, are 5 for $150, $30 a point. The 2 that Fable's piece leaves over have
    ///   no work of another model. With them it would be 7 points, $21 a point.
    /// - Fable: 2 points for $28, $14 a point. The other 2 have no work of Fable. With them it would be $7 a point.
    ///
    /// 10 Fable agents at $7 take 5 points, which are 10 percent of Fable's limit.
    @Test func `a piece of Fable's work alone takes no part in the other price, nor one without it in Fable's`() throws {
        var world = Self.world([.init(-350, 10, fable: 20), .init(-300, 11, fable: 22), .init(-250, 14, fable: 22),
                                .init(-200, 18, fable: 26), .init(-150, 22, fable: 30), .init(-100, 22, fable: 30)],
                               [(-360, 1), (-280, 90), (-180, 60)])
        world.spend(28, at: -230, on: FitWorld.friday, "claude-fable-5-2")
        world.ran(5, "claude-fable-5-2", "high", minutes: 8, dollars: 7)
        #expect(try Self.takes(world) == Self.atThirty)
        #expect(try world.rows("Work", "10 fable high") == [
            "Weekly, takes about 5%, rarely more than 15%. 78% is left until Fri 13:00, so it fits.",
            "Fable, takes about 10%, rarely more than 30%. 70% is left until Fri 13:00, so it fits.",
        ])
    }

    // MARK: - The session

    /// The session resets at -180. From rise to rise of the week, it takes 8 points, then 5 and 7 across its reset: 20 for
    /// 2 points of the week, so 10 for one. The 2 points took $60, so the price is $30.
    @Test func `the session's share is what a point of the week has lately taken of it, across its reset`() throws {
        var world = FitWorld.work()
        world.add("Side", resets: FitWorld.saturday, [
            .init(-300, 10, session: (50, -180)), .init(-250, 11, session: (60, -180)), .init(-200, 12, session: (68, -180)),
            .init(-170, 12, session: (5, 120)), .init(-120, 13, session: (12, 120)), .init(-60, 13, session: (12, 120)),
        ])
        world.spend(30, at: -230, on: FitWorld.saturday)
        world.spend(30, at: -140, on: FitWorld.saturday)
        #expect(try world.rows("Side", "30 opus high") == [
            "Weekly, takes about 3%, rarely more than 9%. 87% is left until Sat 09:00, so it fits.",
            "Session, takes about 30%, rarely more than 90%. 88% is left until Wed 14:00, so it likely fits.",
        ])
        #expect(try world.rows("Side", "90 opus high")[1]
            == "Session, takes about 90%, rarely more than 270%. 88% is left until Wed 14:00, so it does not fit before then.")
    }

    /// The week rises 2 points on $60 while the session takes 20, then 2 on chat while it takes 60. The price is the work's
    /// $30, so 30 agents take 3 points. The session takes 80 for 4 points, 20 for one, so 60 for the 3. By the work alone it
    /// would be 10 for one, and 30.
    @Test func `the session's measure counts the chat that the price leaves out`() throws {
        let world = Self.world([.init(-350, 10, session: (0, 120)), .init(-300, 11, session: (5, 120)), .init(-250, 13, session: (25, 120)),
                                .init(-200, 15, session: (85, 120)), .init(-150, 15, session: (85, 120))], [(-360, 1), (-280, 60)])
        #expect(try world.rows("Work", "30 opus high") == [
            "Weekly, takes about 3%, rarely more than 9%. 85% is left until Fri 13:00, so it fits.",
            "Session, takes about 60%, rarely more than 180%. 15% is left until Wed 14:00, so it does not fit before then.",
        ])
    }

    /// The 2 points for $60 are a price, and the one reading with a session is too few to measure it by.
    @Test func `a session that has no measure yet says what is left`() throws {
        var world = FitWorld.work()
        world.add("Side", resets: FitWorld.saturday, [.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-10, 13, session: (30, 120))])
        world.spend(60, at: -280, on: FitWorld.saturday)
        #expect(try world.rows("Side", "10 opus high")[1] == "Session, 70% is left until Wed 14:00, and what the launch takes of it is not known yet.")
    }
}
