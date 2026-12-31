import Foundation
import Kit
import Testing

/// Every body of `POST /v1/estimate`, answered from `EstimateWorld`'s record, and what the record then keeps. Times are minutes from 14:02. Seven builders with the
/// session's own turns are said at 6.8948 units, 1.4 percent of Personal's week, and `EstimateReadingTests.ended` took 8.45, 1.7.
@Suite("The desk that answers for estimates")
struct EstimateDeskTests {
    typealias Reading = EstimateReadingTests

    /// The table, as the store keeps it: a row is written by its number while it has its loop, and a new one gets the next number.
    struct Table {
        var rows: [Int: EstimateRow] = [:]
        /// Numbers of rows that a later version wrote.
        var unreadable: Set<Int> = []

        /// - `loop`: the conversation that asks, or nil when no session is known to.
        /// - `isWritable`: whether the store takes what comes of it.
        mutating func ask(_ body: String, _ world: EstimateWorld, at minutes: Double = 0, by loop: String? = "c", isWritable: Bool = true) throws -> EstimateAnswer {
            let now = EstimateWorld.time(minutes), ask = try EstimateAsk(json: Data(body.utf8))
            let asker = loop.map { AskingLoop(loop: $0, session: world.session, week: .resets(ResetTime(EstimateWorld.friday))) }
            let sorted = rows.values.sorted { $0.number < $1.number }
            let named: EstimateRow?? = ask.number.flatMap { number in unreadable.contains(number) ? .some(nil) : rows[number].map(Optional.some) }
            let books = EstimateBooks(accounts: world.accounts, hidden: [], readings: world.readings, askings: [], record: world.record, runs: world.runs,
                                      open: sorted.filter { !$0.isSettled }, taught: sorted.filter { $0.took?.held != nil }.reversed(), named: named)
            let desk = EstimateDesk(ask, from: asker, books, TimeWords(timeZone: TimeZone(identifier: "Europe/London")!, now: now))
            guard isWritable else { return desk.answer(nil) }
            for row in desk.rows { rows[row.number] = row }
            if let word = desk.word, let row = rows[word.number] {
                rows[word.number] = EstimateRow(number: row.number, at: row.said.at, loop: row.loop, said: row.saidJSON, overAt: word.overAt, took: row.tookJSON)
            }
            let numbers = desk.new.map { kept in
                let number = (rows.keys.max() ?? 0) + 1
                rows[number] = EstimateRow(number: number, at: kept.at, loop: loop!, said: kept.json, overAt: nil, took: nil)
                return number
            }
            return desk.answer(numbers)
        }

        mutating func text(_ body: String, _ world: EstimateWorld, at minutes: Double = 0, by loop: String? = "c") throws -> String { try ask(body, world, at: minutes, by: loop).text }
    }

    static func layout(_ lines: String...) -> String { #"{"name": "seven stories", "lines": [\#(lines.joined(separator: ", "))]}"# }
    static let seven = layout(EstimateWorld.builders()), eight = layout(EstimateWorld.builders(8))
    static let number = "This is estimate 1. Asked for by that number, it says how its work goes. When the work is over, say so with the number: it then says what the work took, and the next estimates learn from it."

    /// A table with the estimate of seven builders, and the world where they have ended at 61.
    static func ended() throws -> (Table, EstimateWorld) {
        var table = Table()
        _ = try table.ask(#"{"layout": \#(seven)}"#, .unlearned())
        return (table, Reading.ended())
    }

    // MARK: - An estimate

    @Test func `a layout gets its estimate and its number, and is kept with its loop`() throws {
        var table = Table()
        let said = try table.text(#"{"layout": \#(Self.seven), "files": {}}"#, .unlearned())
        #expect(said.hasPrefix("QotaFolio's estimate at Mon 28 Dec 14:02 (Europe/London): seven stories,") && said.contains("  Weekly, takes about 1.4% (0.4 to 5%). 95% is left until Fri 13:00, so it fits.\n"))
        #expect(said.hasSuffix("\n" + Self.number))
        let row = try #require(table.rows[1])
        #expect(row.loop == "c" && row.said.at == EstimateWorld.now && row.overAt == nil && row.took == nil && table.rows.count == 1)
    }

    /// The first is kept too when it has no number yet, and not when it has one.
    @Test func `two layouts are set beside each other, and each has a number`() throws {
        var table = Table()
        let end = " Asked for by its number, each says how its work goes. When the work is over, say so with the number: it then says what the work took, and the next estimates learn from it."
        let both = try table.text(#"{"layout": \#(Self.eight), "beside": {"layout": \#(Self.seven)}}"#, .unlearned())
        #expect(both.hasPrefix("QotaFolio's comparison at ") && both.hasSuffix("\nThe first is estimate 1, and as changed it is estimate 2." + end))
        #expect(table.rows.mapValues { $0.said.lines[0].agents?.highest } == [1: 7, 2: 8])
        let third = try table.text(#"{"layout": \#(Self.layout(EstimateWorld.builders(9))), "beside": {"number": 2, "layout": \#(Self.eight)}}"#, .unlearned())
        #expect(third.hasSuffix("\nThe first is estimate 2, and as changed it is estimate 3." + end) && table.rows.count == 3)
        #expect(try table.ask(#"{"layout": \#(Self.eight), "beside": {"number": 2, "layout": \#(Self.seven)}}"#, .unlearned())
            == .refused("Estimate 2 was not made from the layout in beside. Beside a number stands the layout that its estimate was made from."))
        #expect(table.rows.count == 3)
    }

    /// The changed line may leave out its size and take the first's. What is kept of it has the size, and the caller's own layout has none and is that estimate's all the same.
    @Test func `a size that a layout leaves out fits any`() throws {
        var table = Table()
        let sized = EstimateWorld.builders(7, EstimateWorld.size(1.4)), checker = EstimateWorld.line("checker", EstimateWorkTests.opus + "1}" + EstimateWorld.size(1))
        let changed = Self.layout(EstimateWorld.builders(), checker)
        _ = try table.ask(#"{"layout": \#(changed), "beside": {"layout": \#(Self.layout(sized))}}"#, .unlearned())
        #expect(table.rows[2]?.said.lines[0].size == 1.4)
        let again = try table.text(#"{"number": 2, "layout": \#(changed)}"#, .unlearned(), at: 5)
        #expect(again.contains(": seven stories.") && !again.contains("is not the one"))
    }

    @Test func `when one of the two says sizes and the other none, nothing is kept`() throws {
        var table = Table()
        let sized = Self.layout(EstimateWorld.builders(8, EstimateWorld.size(1.4)))
        let said = try table.text(#"{"layout": \#(sized), "beside": {"layout": \#(Self.seven)}}"#, .unlearned())
        #expect(said.hasPrefix("These two layouts are not set beside each other yet.") && !said.contains("estimate 1") && table.rows.isEmpty)
    }

    @Test func `a layout measured for its sizes is kept once every line has one`() throws {
        var table = Table()
        let read = try table.text(#"{"layout": \#(Self.seven), "measure": true}"#, .unlearned())
        #expect(read.hasPrefix("The layout is read: 1 line, and no size on it.") && !read.contains("estimate 1") && table.rows.isEmpty)
        let changed = try table.text(#"{"layout": \#(Self.eight), "measure": true, "beside": {"layout": \#(Self.layout(EstimateWorld.builders(7, EstimateWorld.size(1.4))))}}"#, .unlearned())
        #expect(changed.hasPrefix(#"The layout is read: 1 line. "builders" has changed, and it has no size yet."#) && table.rows.isEmpty)
        #expect(try table.text(#"{"layout": \#(Self.layout(EstimateWorld.builders(7, EstimateWorld.size(1)))), "measure": true}"#, .unlearned()).hasSuffix(Self.number))
    }

    @Test func `a head-count says that nothing was read, and is not kept`() throws {
        var table = Table()
        let said = try table.text(#"{"agents": "6 opus high 60"}"#, .worked())
        #expect(said.hasPrefix("QotaFolio's estimate at ") && said.contains("Nothing of the work was read.") && !said.contains("number, it says") && table.rows.isEmpty)
    }

    /// 41,200 bytes over four are 10,300 tokens for the one path, and nothing says the other, so it is not there.
    @Test func `the files are those that the caller measured`() throws {
        var table = Table()
        let line = EstimateWorld.builders(7, #", "reads": ["/w/a.md", "/w/b.md"]"#)
        let said = try table.text(#"{"layout": \#(Self.layout(line)), "files": {"/w/a.md": 41200}}"#, .unlearned())
        #expect(said.contains("Not counted: /w/b.md (not there), and any use") && !said.contains("/w/a.md"))
    }

    @Test func `an estimate that no session is known to have asked for, and one that could not be written, have no number`() throws {
        var table = Table()
        let unknown = "not known. The model, effort or context of the session that asks is not known."
        let nobody = try table.text(#"{"layout": \#(Self.seven)}"#, .unlearned(), by: nil)
        #expect(nobody.hasSuffix("\nNo session is known to have asked for this, so it is not kept and has no number.") && nobody.contains(unknown) && table.rows.isEmpty)
        // Of a session that is known its model, its effort or its context may not be. Its estimate is kept, and the same is said of it.
        var known = Table(), world = EstimateWorld.unlearned()
        world.session = nil
        let kept = try known.text(#"{"layout": \#(Self.seven)}"#, world)
        #expect(kept.hasSuffix("\n" + Self.number) && kept.contains(unknown) && !kept.contains("hich session asks"))
        let full = try table.ask(#"{"layout": \#(Self.seven)}"#, .unlearned(), isWritable: false).text
        #expect(full.contains("Weekly, takes about 1.4%") && full.hasSuffix("\nIt could not be kept, so it has no number."))
    }

    // MARK: - Asked for again

    /// `EstimateReadingTests` has the reading at 29 and the account at 78 whole, worked by hand.
    @Test func `by its number a reading, and with the word an account`() throws {
        var (table, world) = try Self.ended()
        let reading = try table.text(#"{"number": 1}"#, Reading.begun(), at: 29)
        #expect(reading.hasPrefix("QotaFolio's estimate of Mon 28 Dec 14:02 (Europe/London), as it stands at 14:31. 3 of 7 agents have ended, and 1 runs."))
        #expect(table.rows[1]?.took?.lines[0].ran == 4 && table.rows[1]?.took?.running == 1 && table.rows[1]?.took?.held == nil)
        let account = try table.text(#"{"number": 1, "over": true, "layout": \#(Self.seven)}"#, world, at: 78)
        #expect(account.hasPrefix("QotaFolio's account of the estimate of Mon 28 Dec 14:02 (Europe/London), at 15:20: seven stories.\n\nOn Personal's week it took 1.7%. The estimate was about 1.4% (0.4 to 5%), so it ended inside its range."))
        #expect(account.contains("  builders, 7 Opus agents at high    1.1%         1.4%\n"))
        let row = try #require(table.rows[1]), held = try #require(row.took?.held)
        #expect(row.overAt == EstimateWorld.time(78) && row.loop == "c" && isNear(held.said, 6.8948) && isNear(held.took, 8.45))
        #expect(try table.text(#"{"number": 1, "layout": \#(Self.eight)}"#, world, at: 90).contains("\nThe layout handed in is not the one that this estimate was made from, so its parts go by number."))
    }

    /// The next estimate learns from it: 8.45 over 6.8948 is 1.23, inside 0.317 to 3.46, and not under.
    @Test func `an estimate teaches with the word, and without it teaches nothing`() throws {
        var (table, world) = try Self.ended()
        #expect(try table.text(#"{"layout": \#(Self.seven)}"#, world, at: 4000).contains("none of your estimates can be held against its work yet"))
        #expect(table.rows[1]?.took != nil && table.rows[1]?.took?.held == nil)
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 4001)
        #expect(try table.text(#"{"layout": \#(Self.seven)}"#, world, at: 4002)
            .contains("Your one estimate whose work was said to be over ended inside its range, and not under the likely figure. It says nothing of what a session does itself"))
    }

    /// The word is at 78. At 200 it is said again, when a builder more has run since, and nothing of the row changes. Taken back, the hour has long passed for that one, which no
    /// line is short of: it is other work, and the row teaches nothing.
    @Test func `the first word stands until it is taken back`() throws {
        var (table, world) = try Self.ended()
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 78)
        let row = table.rows[1]
        world.launch("another", taking: 50, at: 150)
        #expect(try table.text(#"{"number": 1, "over": true}"#, world, at: 200).hasPrefix("QotaFolio's account"))
        #expect(table.rows[1] == row)
        let back = try table.text(#"{"number": 1, "over": false}"#, world, at: 201)
        #expect(back.contains("1 Opus agent at high began at 16:32, after an hour in which nothing of it ran, and no part was short of it. It is taken as other work."))
        #expect(table.rows[1]?.overAt == nil && table.rows[1]?.took?.held == nil && table.rows[1]?.took?.other?.who.map(\.agents) == [1])
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 202)
        #expect(table.rows[1]?.overAt == EstimateWorld.time(202) && table.rows[1]?.took?.held != nil)
    }

    @Test func `the word from another conversation prints the account and is not taken`() throws {
        var (table, world) = try Self.ended()
        for loop in ["d", nil] {
            let said = try table.text(#"{"number": 1, "over": true}"#, world, at: 70, by: loop)
            #expect(said.hasPrefix("QotaFolio's account") && said.contains("\nThe conversation that asked has not said that its work is over."))
            #expect(table.rows[1]?.overAt == nil && table.rows[1]?.took?.held == nil)
        }
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 71)
        _ = try table.ask(#"{"number": 1, "over": false}"#, world, at: 72, by: "d")
        #expect(table.rows[1]?.overAt == EstimateWorld.time(71))
        // Taken back by the one that asked, it is a reading until the hour has passed.
        #expect(try table.text(#"{"number": 1, "over": false}"#, world, at: 73).hasPrefix("QotaFolio's estimate of "))
    }

    /// Three builders end at 6 and the word comes at 20, which is 14:22. The repair at 30 fits no line, and it and the message at 32 are of the work by the hour, which would run to 66.
    /// So is a message at 95, because one is of the work after any pause under three days, and an agent at 90 is other work.
    @Test func `an account says what an early word leaves out of the work`() throws {
        var table = Table(), world = EstimateWorld.unlearned()
        _ = try table.ask(#"{"layout": \#(Self.layout(EstimateWorld.builders(3)))}"#, world)
        for id in ["one", "two", "three"] { world.launch(id, taking: 1, at: 1) }
        #expect(try !table.text(#"{"number": 1, "over": true}"#, world, at: 20).contains("since then"))
        let ended = world, head = "\nThe conversation that asked said at 14:22 that the work was over, so "

        world.launch("repair", taking: 1, at: 30)
        world.launch("its helper", taking: 1, at: 31, by: "repair")
        world.ask("one", taking: 1, at: 32)
        let both = head + "1 Opus agent at high and 1 message since then are not counted. If they are of this work, it can say with the number that it is not over."
        for loop in ["c", "d"] { #expect(try table.text(#"{"number": 1}"#, world, at: 40, by: loop).contains(both)) }
        #expect(table.rows[1]?.took?.lines[0].ran == 3 && table.rows[1]?.took?.inNoPart.who == [])
        var back = table
        #expect(try !back.text(#"{"number": 1, "over": false}"#, world, at: 41).contains("since then"))
        #expect(back.rows[1]?.took?.inNoPart.who.map(\.agents) == [1] && back.rows[1]?.took?.inNoPart.messages == 1)

        world = ended
        world.launch("next work", taking: 1, at: 90)
        #expect(try !table.text(#"{"number": 1}"#, world, at: 100).contains("since then"))
        world.ask("one", taking: 1, at: 95)
        #expect(try table.text(#"{"number": 1}"#, world, at: 100).contains(head + "1 message since then is not counted. If it is of this work, it can say with the number that it is not over."))
        // Three days after 6 are 4,326 minutes: the row is settled, and nothing more can be said of it.
        #expect(try !table.text(#"{"number": 1}"#, world, at: 4327).contains("since then") && table.rows[1]?.isSettled == true)
    }

    /// A pane is one piece with all its turns, so what it was asked after the word is told by its turns.
    @Test func `an account says what a pane was asked after an early word`() throws {
        var table = Table(), world = EstimateWorld.unlearned()
        _ = try table.ask(#"{"layout": \#(Self.layout(EstimateWorkTests.line("lead", 1, #", "kind": "pane""#)))}"#, world)
        world.launch("lead", taking: 1, at: 1, kind: .pane)
        world.ask("lead", taking: 1, at: 10)
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 20)
        world.ask("lead", taking: 1, at: 30)
        #expect(try table.text(#"{"number": 1}"#, world, at: 40).contains("so 1 message since then is not counted."))
    }

    /// The last agent ended at 61, and three days later are 4,381 minutes. A word at 4,400 is taken before that request settles the row.
    @Test func `the word on a row that the same request settles still counts`() throws {
        var (table, world) = try Self.ended()
        let said = try table.text(#"{"number": 1, "over": true}"#, world, at: 4400), row = try #require(table.rows[1])
        #expect(said.hasPrefix("QotaFolio's account") && !said.contains("did not say"))
        #expect(row.isSettled && row.overAt == EstimateWorld.time(4400) && row.took?.held != nil && !(row.tookJSON!.contains("Explore")))
        // Another request had settled this one before the word came.
        (table, world) = try Self.ended()
        _ = try table.ask(#"{"agents": "1 opus high"}"#, world, at: 4400)
        let settled = try #require(table.rows[1])
        let late = try table.text(#"{"number": 1, "over": true}"#, world, at: 4401)
        #expect(settled.isSettled && table.rows[1] == settled && settled.overAt == nil && settled.took?.held == nil)
        #expect(late.hasPrefix("QotaFolio's account") && late.hasSuffix("\nThe conversation that asked did not say that its work was over before this estimate was finished with."))
        #expect(late.contains("Part 1, 7 Opus agents at high") && late.contains("1 Haiku agent at low\n"))
    }

    /// Three days are 4,320 minutes.
    @Test func `one that nothing was launched for is settled three days after it was made`() throws {
        var table = Table()
        _ = try table.ask(#"{"layout": \#(Self.seven)}"#, .unlearned())
        #expect(try table.text(#"{"number": 1}"#, .unlearned(), at: 4319).contains("None of 7 agents has ended, and none runs.") && table.rows[1]?.isSettled == false)
        let said = try table.text(#"{"number": 1}"#, .unlearned(), at: 4321)
        #expect(said.contains("\nNo agent was launched for this estimate.\n") && said.hasSuffix("did not say that its work was over before this estimate was finished with."))
        #expect(table.rows[1]?.isSettled == true && table.rows[1]?.took == nil)
    }

    /// The runs of before the thirty days are gone, so what it took stands as it was last worked out.
    @Test func `one that is thirty days old is not worked out from what is left of its runs`() throws {
        var (table, world) = try Self.ended()
        _ = try table.ask(#"{"number": 1}"#, world, at: 70)
        let took = try #require(table.rows[1]?.took)
        world.runs = []
        _ = try table.ask(#"{"number": 1, "over": true}"#, world, at: 43_201)
        let row = try #require(table.rows[1])
        #expect(row.isSettled && row.took?.lines == took.lines && row.took?.held != nil)
    }

    /// Both ask at 14:02 and at 14:12. What the first launched at 1 is not of the second.
    @Test func `a reading says which later estimates are of the same conversation`() throws {
        var table = Table(), world = EstimateWorld.unlearned()
        _ = try table.ask(#"{"layout": \#(Self.seven)}"#, world)
        world.launch("one", taking: 1, at: 1)
        _ = try table.ask(#"{"layout": \#(Self.eight)}"#, world, at: 10)
        let line = "\nEstimate 2 was asked for by the same conversation at 14:12, so what was launched since can be of that one."
        #expect(try table.text(#"{"number": 1}"#, world, at: 12).contains(line))
        #expect(try !table.text(#"{"number": 2}"#, world, at: 12).contains("same conversation"))
        // An account in which nothing began since says nothing of it.
        #expect(try !table.text(#"{"number": 1, "over": true}"#, world, at: 13).contains("same conversation"))
        _ = try table.ask(#"{"layout": \#(Self.eight)}"#, world, at: 14)
        _ = try table.ask(#"{"number": 1, "over": false}"#, world, at: 15)
        #expect(try table.text(#"{"number": 1}"#, world, at: 16)
            .contains("\nEstimates 2 and 3 were asked for by the same conversation, the first of them at 14:12, so what was launched since can be of those."))
        #expect(table.rows[1]?.took?.lines[0].ran == 1 && table.rows[2]?.took == nil)
    }

    @Test func `a number that is not there is refused, and one of a later version`() throws {
        var table = Table(unreadable: [12])
        #expect(try table.ask(#"{"number": 11}"#, .unlearned()) == .refused("No estimate 11 is kept. One that nobody acted on goes after thirty days."))
        #expect(try table.ask(#"{"number": 12, "over": true}"#, .unlearned()) == .refused("Estimate 12 was kept by a later version of QotaFolio, and this one cannot read it."))
    }

    @Test func `a word that could not be written is said to be so`() throws {
        var (table, world) = try Self.ended()
        #expect(try table.ask(#"{"number": 1, "over": true}"#, world, at: 78, isWritable: false).text.hasSuffix("\nThat its work is over could not be kept."))
        #expect(try !table.ask(#"{"number": 1}"#, world, at: 78, isWritable: false).text.contains("could not"))
    }

    // MARK: - What is refused

    @Test(arguments: [
        ("[]", "The request is not a JSON object."), ("{", "The request is not a JSON object."), ("{}", "The request asks for nothing. It holds a layout,"),
        (#"{"layuot": {}}"#, #"The request has a field "layuot", which nothing reads. Its fields are layout, beside, files, measure, agents, number, over and agent."#),
        (#"{"number": 1, "files": {}}"#, "The request: files does not go with number. Beside number there can be over and layout."),
        (#"{"agents": "6 opus high", "layout": {}}"#, "The request: layout does not go with agents. agents stands alone."),
        (#"{"layout": {}, "over": true}"#, "The request: over does not go with layout. Beside layout there can be beside, files and measure."),
        (#"{"over": true}"#, "The request asks for nothing."), (#"{"number": "12"}"#, "The request: number is not such a number."), (#"{"number": 1.5}"#, "The request: number is not such a number."),
        (#"{"number": 1, "over": 1}"#, "The request: over is neither true nor false."), (#"{"agents": "six opus"}"#, "The request: agents does not read as a head-count: "),
        (#"{"agents": 6}"#, "The request: agents is not a text with something in it."), (#"{"layout": {}}"#, "The layout: name is missing."), (#"{"layout": 4}"#, "The layout is not an object."),
        // The request is the first level, so 31 lists more are 32 levels and are read, and 32 are one too many.
        (#"{"layout": \#(String(repeating: "[", count: 31) + String(repeating: "]", count: 31))}"#, "The layout is not an object."),
        (#"{"layout": \#(String(repeating: "[", count: 32) + String(repeating: "]", count: 32))}"#, "The request is not a JSON object."),
        (#"{"layout": LAYOUT, "beside": {"number": 1}}"#, "The request: beside has no layout."), (#"{"layout": LAYOUT, "beside": {"layout": {"name": "a"}}}"#, "Of the first layout, in beside: The layout: lines is not a list"),
        (#"{"layout": LAYOUT, "beside": {"layout": LAYOUT, "files": {}}}"#, #"The request: beside has a field "files", which nothing reads."#),
        (#"{"layout": LAYOUT, "files": []}"#, "The request: files is not an object."), (#"{"layout": LAYOUT, "files": {"/w/a.md": -1}}"#, "The request: files says no size of /w/a.md that is"),
        (#"{"layout": LAYOUT, "files": {"/w": {"/w/a.md": 1000000000001}}}"#, "The request: files says no size of /w/a.md that is"), (#"{"layout": LAYOUT, "files": {"/w/a.md": 1.5}}"#, "The request: files says no size of"),
        (#"{"layout": LAYOUT, "files": {"/w/a.md": "big"}}"#, "The request: files says no size of"), (#"{"number": 1, "agent": ""}"#, "The request: agent is not a text with something in it."),
    ])
    func `what does not read is refused in a sentence`(body: String, why: String) {
        #expect { try EstimateAsk(json: Data(body.replacingOccurrences(of: "LAYOUT", with: Self.seven).utf8)) } throws: { "\($0)".hasPrefix(why) }
    }

    @Test func `the sizes at both bounds are read`() throws {
        _ = try EstimateAsk(json: Data(#"{"layout": \#(Self.seven), "files": {"/w/a.md": 0, "/w": {"/w/b.md": 1000000000000}, "/w/gone.md": null}}"#.utf8))
    }
}

extension EstimateAnswer {
    var text: String {
        switch self {
        case .said(let text), .refused(let text), .failed(let text): text
        }
    }
}
