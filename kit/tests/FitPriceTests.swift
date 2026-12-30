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

    /// 4 points for $100, 2 for $68 and 3 for $102 are 9 points for $270. The newest five alone would say $34 a point, 9%.
    @Test func `a price goes back over the whole record when nothing departs from it`() throws {
        let world = Self.world([.init(-350, 1), .init(-300, 2), .init(-250, 6), .init(-200, 8), .init(-150, 11), .init(-100, 11)],
                               [(-360, 1), (-280, 100), (-230, 68), (-180, 102)])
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

    // MARK: - Three prices

    /// A point is made of $10 of Fable, $40 of Opus or $25 of Sonnet, and the meters read tenths:
    ///
    ///     minute  week  Fable  spent since the poll before
    ///     -450    10    20     $1 of Opus, where the record begins
    ///     -400    10.5  21     $5 of Fable, which starts both walks
    ///     -350    12    21     $60 of Opus, 1.5 points
    ///     -300    13.6  21     $40 of Sonnet, 1.6
    ///     -250    15.6  25     $20 of Fable, 2, which are 4 of its own limit
    ///     -200    17.6  25     $40 of Opus and $25 of Sonnet, 1 and 1
    ///     -150    18.8  25     $30 of Sonnet, 1.2
    ///     -100    20.3  27     $20 of Opus and $10 of Fable, 0.5 and 1
    ///
    /// A thousand agents that each cost a point are 1000 points, and a tenth of a percent off would show.
    @Test(arguments: ["opus", "sonnet", "fable"])
    func `the prices of Fable, Opus and Sonnet come back out of a record made of them`(family: String) throws {
        var world = Self.world([
            .init(-450, 10, fable: 20), .init(-400, 10.5, fable: 21), .init(-350, 12, fable: 21), .init(-300, 13.6, fable: 21),
            .init(-250, 15.6, fable: 25), .init(-200, 17.6, fable: 25), .init(-150, 18.8, fable: 25), .init(-100, 20.3, fable: 27),
        ], [(-460, 1), (-380, 60), (-230, 40), (-130, 20)])
        for (at, dollars) in [(-330, 40.0), (-220, 25), (-180, 30)] { world.spend(dollars, at: at, on: FitWorld.friday, "claude-sonnet-5-5") }
        for (at, dollars) in [(-420, 5.0), (-280, 20), (-120, 10)] { world.spend(dollars, at: at, on: FitWorld.friday, "claude-fable-5-2") }
        for (model, dollars) in [("opus", 40.0), ("sonnet", 25), ("fable", 10)] { world.ran(5, "claude-\(model)-5-5", "low", minutes: 8, dollars: dollars) }
        let rows = try world.rows("Work", "1000 \(family) low")
        #expect(rows[0].hasPrefix("Weekly, takes about 1000%, rarely more than 3000%."))
        #expect(rows.count == (family == "fable" ? 2 : 1))
    }

    /// Three stretches of 2 points: $60, $60, and $51 with $9 of the other model. A point is $30 all the same, so $9 is
    /// three tenths of a point, too little to learn from. $180 over 6 points is $30 for both.
    @Test(arguments: [("opus", "sonnet"), ("sonnet", "opus")])
    func `a model with too little work on the account takes the other's price, and the text says so`(most: String, few: String) throws {
        var world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 15), .init(-150, 17), .init(-100, 17)], [])
        for (at, dollars) in [(-360, 1.0), (-280, 60), (-230, 60), (-180, 51)] { world.spend(dollars, at: at, on: FitWorld.friday, "claude-\(most)-5-5") }
        world.spend(9, at: -170, on: FitWorld.friday, "claude-\(few)-5-5")
        for model in [most, few] { world.ran(5, "claude-\(model)-5-5", "low", minutes: 8, dollars: 3) }
        let row = Self.atThirty + ". 83% is left until Fri 13:00, so it fits."
        #expect(try world.rows("Work", "100 \(most) low") == [row])
        #expect(try world.rows("Work", "100 \(few) low") == [row, "Too little \(few.capitalized) work is on record on this account yet"
            + " to tell its rate from \(most.capitalized)'s, so the figures for \(few.capitalized) use the account's rate for \(most.capitalized)."])
    }

    // MARK: - A step

    /// Stretches of 2 points for these dollars, from the poll at -350 on, every 50 minutes. $60 is the old rate, $30 a point.
    static func steps(_ stretches: [Double], last points: Double = 2) -> FitWorld {
        var polls: [FitWorld.Poll] = [.init(-400, 10), .init(-350, 11)], spend: [(at: Int, dollars: Double)] = [(-410, 1)]
        for (i, dollars) in stretches.enumerated() {
            polls.append(.init(-300 + 50 * i, polls.last!.week + (i == stretches.count - 1 ? points : 2)))
            spend.append((-330 + 50 * i, dollars))
        }
        return world(polls, spend)
    }

    /// Two stretches at the new rate: $60 over 4 points is $15 a point, or $240 is $60. The first starts at -250, 07:50.
    @Test(arguments: [(30.0, "Weekly, takes about 20%, rarely more than 60%"), (120, "Weekly, takes about 5%, rarely more than 15%")])
    func `the price starts again at a step of two times that two stretches show, and a line says since when`(dollars: Double, says: String) throws {
        let world = Self.steps([60, 60, dollars, dollars])
        #expect(try Self.takes(world) == says)
        #expect(try world.rows("Work", "100 opus high").dropFirst()
            == ["This account has counted work at a new rate since Wed 07:50, and its figures use that rate."])
    }

    /// The newest stretch alone: $150 over all 6 points is $25 a point.
    @Test func `one stretch alone starts nothing again`() throws {
        #expect(try Self.steps([60, 60, 30]).rows("Work", "100 opus high") == ["Weekly, takes about 12%, rarely more than 36%. 83% is left until Fri 13:00, so it fits."])
    }

    /// $75 over 5 points at the new rate are $15 a point.
    @Test func `the line about a new rate goes once five points stand on it`() throws {
        #expect(try Self.steps([60, 60, 30, 30, 15], last: 1).rows("Work", "100 opus high")
            == ["Weekly, takes about 20%, rarely more than 60%. 80% is left until Fri 13:00, so it fits."])
    }

    /// Four points with no work behind them, as chat leaves: $120 over 8 points is $15 a point.
    @Test func `points that no work stands behind start nothing again`() throws {
        #expect(try Self.steps([60, 60, 0, 0]).rows("Work", "100 opus high") == ["Weekly, takes about 20%, rarely more than 60%. 81% is left until Fri 13:00, so it fits."])
    }

    /// From Opus at $30 a point to Sonnet at $20, one and a half times as much, and back. A thousand agents of $3 are 100
    /// points of Opus and 150 of Sonnet. Were the change a step, Sonnet would end at Opus's price.
    @Test func `going from Opus to Sonnet and back is no step, and both prices come back`() throws {
        var world = Self.steps([60, 60, 0, 0, 60, 60])
        for minute in [-230, -180] { world.spend(40, at: minute, on: FitWorld.friday, "claude-sonnet-5-5") }
        world.ran(5, "claude-sonnet-5-5", "high", minutes: 8, dollars: 3)
        for (family, says) in [("opus", "Weekly, takes about 100%, rarely more than 300%."), ("sonnet", "Weekly, takes about 150%, rarely more than 450%.")] {
            let rows = try world.rows("Work", "1000 \(family) high")
            #expect(rows[0].hasPrefix(says) && rows.count == 1)
        }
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

    /// Two Claude accounts on one reset get none of its dollars. With a third at $15 a point, they take its price.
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
        #expect(try Self.takes(world) == "Weekly, takes about 20%, rarely more than 60%")
        #expect(try world.rows("Work", "1 opus high").last == "Little work is on record on this account yet, so its figures use the highest rate among the others.")
    }

    /// Work's point is $30 and the hidden account's $15, so 100 agents at $3 are 20 points of a new account.
    @Test func `the dearest price is the fewest dollars, and a hidden account's counts`() throws {
        var world = FitWorld.work()
        world.add("Old", resets: FitWorld.saturday, hidden: true, [.init(-350, 10), .init(-300, 11), .init(-250, 13), .init(-200, 13)])
        world.spend(30, at: -280, on: FitWorld.saturday)
        world.add("New", resets: FitWorld.sunday, [.init(-5, 0)])
        #expect(try world.rows("New", "100 opus high")[0].hasPrefix("Weekly, takes about 20%, rarely more than 60%."))
        #expect(try Self.takes(world) == Self.atThirty)
    }

    /// With no limit of Fable's own, $60 of Opus and $30 of Fable over 3 points are $30 a point for both.
    @Test func `an account with no limit of Fable's own counts Fable's work with Opus's, and has no row for it`() throws {
        var world = Self.world([.init(-350, 10), .init(-300, 11), .init(-250, 14), .init(-200, 14)], [(-360, 1), (-280, 60)])
        world.spend(30, at: -270, on: FitWorld.friday, "claude-fable-5-2")
        world.ran(5, "claude-fable-5-2", "high", minutes: 8, dollars: 6)
        #expect(try world.rows("Work", "50 opus high 25 fable high") == [Self.atThirty + ". 86% is left until Fri 13:00, so it fits."])
    }

    // MARK: - The session

    /// The session resets at -180. From rise to rise of the week, it takes 8 points, then 5 and 7 across its reset: 20 for
    /// 2 points of the week, so 10 for one. These polls have no spend at all, and the price is Work's $30.
    @Test func `the session's share is what a point of the week has lately taken of it, across its reset`() throws {
        var world = FitWorld.work()
        world.add("Side", resets: FitWorld.saturday, [
            .init(-300, 10, session: (50, -180)), .init(-250, 11, session: (60, -180)), .init(-200, 12, session: (68, -180)),
            .init(-170, 12, session: (5, 120)), .init(-120, 13, session: (12, 120)), .init(-60, 13, session: (12, 120)),
        ])
        #expect(try world.rows("Side", "30 opus high") == [
            "Weekly, takes about 3%, rarely more than 9%. 87% is left until Sat 09:00, so it fits.",
            "Session, takes about 30%, rarely more than 90%. 88% is left until Wed 14:00, so it likely fits.",
            "Little work is on record on this account yet, so its figures use the highest rate among the others.",
        ])
        #expect(try world.rows("Side", "90 opus high")[1]
            == "Session, takes about 90%, rarely more than 270%. 88% is left until Wed 14:00, so it does not fit before then.")
    }

    /// One point of the week is too few to measure a session by.
    @Test func `a session that has no measure yet says what is left`() throws {
        var world = FitWorld.work()
        world.add("Side", resets: FitWorld.saturday, [.init(-100, 11, session: (10, 120)), .init(-50, 12, session: (20, 120)), .init(-10, 13, session: (30, 120))])
        #expect(try world.rows("Side", "10 opus high")[1] == "Session, 70% is left until Wed 14:00, and what the launch takes of it is not known yet.")
    }
}
