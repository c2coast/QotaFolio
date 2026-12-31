import Foundation
import Kit
import Testing

/// A made-up record of work for the estimate's tests, at Mon 28 Dec 2026 14:02 in London. Times are minutes from then.
///
/// Work is held in units, dollars at the list's price, which no text says. A million tokens of Opus 5.6 are 4 units read
/// afresh, 5 written for five minutes, 8 written for an hour, 0.2 read from the cache and 20 written by the model.
struct EstimateWorld {
    static let now = Date(timeIntervalSince1970: 1_798_466_520)
    /// Fri 1 Jan 13:00.
    static let friday = time(5698)

    static func time(_ minutes: Double) -> Date { now.addingTimeInterval(minutes * 60) }

    var accounts: [Account] = []
    var readings: [[SentReading]] = []
    var spend: [SpentMinute] = []
    var rows: [AgentRun] = []
    var runs: [Run] = []
    var files: [String: NamedFiles.Found] = [:]
    /// The estimates whose work has ended.
    var ended: [EndedEstimate] = []
    var session: CallingSession? = CallingSession(model: "claude-opus-5-6", effort: .high, context: 200_000)

    /// The record of the page's worked case: ten Opus agents at high, all alike, whose session made four requests until each
    /// reported, eight turns of sessions, and one account.
    ///
    /// An agent makes 20 requests, starts at 20,000 tokens of context and ends at 77,000, and writes 600 at each request:
    /// 77,000 written at 5 a million is 0.385, 893,000 read at 0.2 is 0.1786, and 12,000 at 20 is 0.24: 0.8036 units.
    static func worked() -> EstimateWorld {
        var world = EstimateWorld()
        world.agents(10)
        world.turns(8)
        world.account("Personal")
        return world
    }

    /// The same with its ten agents out at once. They are then one body of work with nothing before it to be said from, so no past
    /// body sets a level or a range: every range is from 0.317 to 3.46 times the likely figure, as `RangeTests` works out. The four requests for each agent are the assumed ones.
    static func unlearned() -> EstimateWorld {
        var world = worked()
        for place in world.runs.indices where world.runs[place].kind == .subagent {
            (world.runs[place].startedAt, world.runs[place].endedAt) = (time(-30_000), time(-29_994))
        }
        return world
    }

    /// An account whose week reads 5, or what is `used`, and resets on Friday, where a point has lately cost 5 units of a model: the week rose a
    /// point from -350 to -300 and another to -250, with 5 units spent in each. The rise at -350 opens the first piece.
    mutating func account(_ name: String, model: String? = "claude-opus-5-6", resets: Date = friday, used: Double = 5) {
        let account = Account(id: AccountID(name), provider: .anthropic, name: name, order: accounts.count, status: .connected, identity: nil)
        accounts.append(account)
        let polls = [(-400.0, 2.0), (-350, 3), (-300, 4), (-250, 5), (-200, 5), (-150, 5), (-100, 5), (-50, 5), (-1, 5)]
        readings.append(polls.map { SentReading(account: account.id, at: Self.time($0), limits: [.init(kind: .week, used: $1 + used - 5, resets: resets)]) })
        guard let model else { return }
        for minute in [-410.0, -320, -270] { spend.append(SpentMinute(at: Self.time(minute), week: ResetTime(resets), model: model, dollars: 5)) }
    }

    /// Agents alike, each launched an hour after the one before by the session `c`. `starts` are the session's requests when
    /// it began and when it ended. The names go on from those there are.
    mutating func agents(
        _ count: Int, _ model: String = "claude-opus-5-6", _ effort: String = "high", kind: Run.Kind = .subagent, type: String? = nil, parent: String = "c",
        requests: Int = 20, context: (Int, Int) = (20_000, 77_000), tokens: Run.Tokens = Run.Tokens(input: 0, written5m: 77_000, written1h: 0, read: 893_000, output: 12_000),
        minutes: Double = 6, session counts: (Int, Int)? = (10, 13), outcome: Run.Outcome? = .answer
    ) {
        for _ in 0..<count {
            let place = runs.count, id = "a\(place)"
            runs.append(Self.run(id, id, kind, .launch, parent: parent, model, effort, type: type, at: Double(place * 60 - 30_000), minutes: minutes, requests: requests,
                                 context: context, tokens: tokens, outcome: outcome, session: counts, briefChars: 4000, answerChars: 2000))
        }
    }

    /// Agents that took so many units each, all of it written by the model.
    mutating func agents(_ count: Int, taking units: Double, _ effort: String = "high", kind: Run.Kind = .subagent, type: String? = nil, outcome: Run.Outcome? = .answer) {
        agents(count, "claude-opus-5-6", effort, kind: kind, type: type, tokens: Self.units(units), outcome: outcome)
    }

    /// A later turn of the last agent.
    mutating func turn(_ opened: Run.Opened, taking units: Double) {
        let last = runs.last!
        runs.append(Self.run("\(last.agent)-\(runs.count)", last.agent, last.kind, opened, parent: last.parent, last.model, last.effort!, type: last.type,
                             at: last.endedAt.timeIntervalSince(Self.now) / 60 + 1, minutes: 2, requests: 5, context: (77_000, 80_000),
                             tokens: Self.units(units), outcome: .answer, session: nil))
    }

    /// Ten agents of Sonnet at high that took a unit each, long before any body, in the older table, which does not say who
    /// launched them. So Sonnet has a usual agent of 1 unit, and these are in no body of work.
    mutating func usualSonnet() {
        for place in 0..<10 { rows.append(Self.sonnet("s\(place)", 1, endedAt: -40_000)) }
    }

    static func sonnet(_ agent: String, _ units: Double, endedAt end: Double) -> AgentRun {
        AgentRun(agent: agent, model: "claude-sonnet-5-6", effort: "high", startedAt: time(end - 5), endedAt: time(end), dollars: units)
    }

    /// A body of work: agents of Sonnet at high that the session `lead` launches at the same moment, each for ten minutes and so
    /// many units, all of it written by the model. They are of the lead's own conversation, or of another when an agent leads.
    mutating func body(_ lead: String, at start: Double, taking units: [Double], in conversation: String? = nil) {
        for one in units {
            let id = "\(lead)-\(runs.count)"
            runs.append(Self.run(id, id, .subagent, .launch, parent: lead, in: conversation ?? lead, "claude-sonnet-5-6", "high", type: nil, at: start, minutes: 10, requests: 5,
                                 context: (20_000, 30_000), tokens: Run.Tokens(input: 0, written5m: 0, written1h: 0, read: 0, output: Int((one * 100_000).rounded())),
                                 outcome: .answer, session: nil))
        }
    }

    /// Ten sessions that each had three agents of Sonnet out at once, which took half of the usual unit.
    mutating func tenBodiesAtHalf() {
        usualSonnet()
        for lead in 0..<10 { body("l\(lead)", at: -20_000, taking: [0.5, 0.5, 0.5]) }
    }

    /// Estimates whose work took so many times what was said, a unit each, with a range of 0.3 to 3.5 times.
    mutating func estimates(_ took: [Double]) {
        ended += took.enumerated().map { EndedEstimate(endedAt: Self.time(Double($0 - 10_000)), said: 1, took: $1, ends: 0.3...3.5)! }
    }

    /// Turns of sessions, of four requests, each of which writes 2,000 tokens to the hour's cache and says 500, and leaves 1,500 in the context.
    mutating func turns(_ count: Int, _ model: String = "claude-opus-5-6", _ effort: String = "high", written: Int = 2000) {
        for place in 0..<count {
            runs.append(Self.run("m\(runs.count)", "c", .main, .person, parent: nil, model, effort, type: nil, at: Double(place * 30 - 5000), minutes: 5, requests: 4,
                                 context: (100_000, 104_500), tokens: Run.Tokens(input: 0, written5m: 0, written1h: 4 * written, read: 412_000, output: 2000),
                                 outcome: .answer, session: nil))
        }
    }

    /// So many units of Opus: 50,000 tokens written by the model are one.
    static func units(_ units: Double) -> Run.Tokens { Run.Tokens(input: 0, written5m: 0, written1h: 0, read: 0, output: Int((units * 50_000).rounded())) }

    static func run(
        _ turn: String, _ agent: String, _ kind: Run.Kind, _ opened: Run.Opened, parent: String?, in conversation: String = "c", _ model: String, _ effort: String, type: String?, at start: Double,
        minutes: Double, requests: Int, context: (Int, Int), tokens: Run.Tokens, outcome: Run.Outcome?, session: (Int, Int)?, background: Bool? = nil,
        briefChars: Int? = nil, answerChars: Int? = nil
    ) -> Run {
        Run(turn: turn, agent: agent, conversation: conversation, parent: parent, kind: kind, type: type, workflow: nil, background: background, opened: opened, whole: true,
            model: model, effort: effort, startedAt: time(start), endedAt: time(start + minutes), outcome: outcome, requests: requests,
            first: context.0, last: context.1, tokens: tokens, answerChars: answerChars, parentAtStart: session?.0, parentAtEnd: session?.1, briefChars: briefChars)
    }

    // MARK: - The work of an estimate

    /// The estimate that the session `c` made now, as it is kept: from the runs that had ended.
    func kept(_ takeoff: Takeoff) -> KeptEstimate { KeptEstimate(estimate(takeoff), by: "c", runs: runs) }

    /// An agent launched so many minutes from now, that took so many units, all of it written by the model.
    mutating func launch(
        _ id: String, taking units: Double, at start: Double, minutes: Double = 5, _ model: String = "claude-opus-5-6", _ effort: String = "high", type: String? = nil,
        kind: Run.Kind = .subagent, by parent: String = "c", outcome: Run.Outcome? = .answer, isWhole: Bool = true, session counts: (Int, Int)? = nil
    ) {
        // A unit of Sonnet is 100,000 tokens written by the model, and one of Haiku two million.
        let tokens = Int((units * (model.contains("sonnet") ? 100_000 : model.contains("haiku") ? 2_000_000 : 50_000)).rounded())
        var run = Self.run(id, id, kind, .launch, parent: parent, model, effort, type: type, at: start, minutes: minutes, requests: 5, context: (20_000, 30_000),
                           tokens: Run.Tokens(input: 0, written5m: 0, written1h: 0, read: 0, output: tokens), outcome: outcome, session: counts)
        run.whole = isWhole
        if kind == .workflow { run.workflow = "w" }
        runs.append(run)
    }

    /// A later turn of an agent.
    mutating func ask(_ agent: String, taking units: Double, at start: Double, minutes: Double = 2, opened: Run.Opened = .message, session counts: (Int, Int)? = nil) {
        let launch = runs.first { $0.agent == agent }!
        runs.append(Self.run("\(agent) at \(start)", agent, launch.kind, opened, parent: launch.parent, launch.model, launch.effort!, type: launch.type, at: start, minutes: minutes,
                             requests: 5, context: (30_000, 40_000), tokens: Self.units(units), outcome: .answer, session: counts))
    }

    /// What the agents of each line came to, so many minutes from now. `over`: when the session said that the work was over.
    func account(_ kept: KeptEstimate, at minutes: Double, over: Double? = nil) -> EstimateAccount {
        EstimateAccount(of: kept, by: "c", runs: runs, rows: rows, overAt: over.map(Self.time), at: Self.time(minutes))
    }

    // MARK: - An answer

    /// A layout with these lines.
    static func layout(_ lines: String..., more: String = "") throws -> Takeoff {
        try Takeoff(json: Data(#"{"name": "seven stories", \#(more)"lines": [\#(lines.joined(separator: ", "))]}"#.utf8))
    }

    /// The line `builders` of so many Opus agents at high, and any field besides.
    static func builders(_ count: Int = 7, _ more: String = "") -> String {
        #"{"id": "builders", "does": "builds one story from its ticket", "agents": {"model": "opus", "effort": "high", "count": {"counted": \#(count)}\#(more)}}"#
    }

    /// A line's `size` field.
    static func size(_ times: Double) -> String { #", "size": {"assumed": \#(times), "why": "one story is usual"}"# }

    static func line(_ id: String, _ agents: String) -> String { #"{"id": "\#(id)", "does": "checks one build", "agents": {\#(agents)}}"# }

    var record: WorkRecord { WorkRecord(spend: spend.sorted { $0.at < $1.at }, runs: rows, readings: readings.map { $0.map(\.reading) }) }

    func estimate(_ takeoff: Takeoff) -> Estimate {
        Estimate(of: takeoff, files: NamedFiles(files), session: session, runs: runs, record: record, ended: ended, at: Self.now)
    }

    /// What the lines without a size are measured against, or nil when the layout is to be priced.
    func yardsticks(_ takeoff: Takeoff, beside first: Takeoff? = nil) -> String? {
        Yardsticks(of: takeoff, beside: first, files: NamedFiles(files), session: session, runs: runs, record: record, at: Self.now).map(YardstickText.text)
    }

    func comparison(_ first: Takeoff, _ changed: Takeoff) throws(Comparison.Unlike) -> Comparison {
        try Comparison(of: first, beside: changed, files: NamedFiles(files), session: session, runs: runs, record: record, ended: ended, at: Self.now)
    }

    func text(_ takeoff: Takeoff) -> String {
        EstimateText.text(estimate(takeoff), on: shown())
    }

    /// The accounts, as they stand at a moment, for a session on Personal or on none that is known.
    func shown(at now: Date = now, isSessionKnown: Bool = true) -> EstimateAccounts {
        EstimateAccounts(accounts, hidden: [], readings: readings, askings: [], record: record,
                         words: TimeWords(timeZone: TimeZone(identifier: "Europe/London")!, now: now), sessionWeek: isSessionKnown ? .resets(ResetTime(Self.friday)) : nil)
    }

    /// The lines of the answer, without what leads them in.
    func said(_ takeoff: Takeoff) -> [String] { text(takeoff).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) } }
}

extension Estimate {
    /// The units of a line at its likely figure, over every model.
    func units(_ id: LineID) throws -> Double { try #require(try sized(id).likely).values.reduce(0, +) }
    func one(_ id: LineID) throws -> Double { try #require(try sized(id).one).values.reduce(0, +) }
    func sized(_ id: LineID) throws -> Sized { try #require(lines.first { $0.line == id }) }
}

func isNear(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-9 }
