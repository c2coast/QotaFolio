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
    var session = CallingSession(model: "claude-opus-5-6", effort: .high, context: 200_000)
    var ran: [LineID: [String]] = [:]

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

    /// An account whose week reads 5 and resets on Friday, where a point has lately cost 5 units of a model: the week rose a
    /// point from -350 to -300 and another to -250, with 5 units spent in each. The rise at -350 opens the first piece.
    mutating func account(_ name: String, model: String? = "claude-opus-5-6", resets: Date = friday) {
        let account = Account(id: AccountID(name), provider: .anthropic, name: name, order: accounts.count, status: .connected, identity: nil)
        accounts.append(account)
        let polls = [(-400.0, 2.0), (-350, 3), (-300, 4), (-250, 5), (-200, 5), (-150, 5), (-100, 5), (-50, 5), (-1, 5)]
        readings.append(polls.map { SentReading(account: account.id, at: Self.time($0), limits: [.init(kind: .week, used: $1, resets: resets)]) })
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

    /// Turns of sessions, of four requests, each of which writes 2,000 tokens to the hour's cache and says 500.
    mutating func turns(_ count: Int) {
        for place in 0..<count {
            runs.append(Self.run("m\(place)", "c", .main, .person, parent: nil, "claude-opus-5-6", "high", type: nil, at: Double(place * 30 - 5000), minutes: 5, requests: 4,
                                 context: (100_000, 106_000), tokens: Run.Tokens(input: 0, written5m: 0, written1h: 8000, read: 412_000, output: 2000),
                                 outcome: .answer, session: nil))
        }
    }

    /// So many units of Opus: 50,000 tokens written by the model are one.
    static func units(_ units: Double) -> Run.Tokens { Run.Tokens(input: 0, written5m: 0, written1h: 0, read: 0, output: Int((units * 50_000).rounded())) }

    static func run(
        _ turn: String, _ agent: String, _ kind: Run.Kind, _ opened: Run.Opened, parent: String?, _ model: String, _ effort: String, type: String?, at start: Double,
        minutes: Double, requests: Int, context: (Int, Int), tokens: Run.Tokens, outcome: Run.Outcome?, session: (Int, Int)?, background: Bool? = nil,
        briefChars: Int? = nil, answerChars: Int? = nil
    ) -> Run {
        Run(turn: turn, agent: agent, conversation: "c", parent: parent, kind: kind, type: type, workflow: nil, background: background, opened: opened, whole: true,
            model: model, effort: effort, startedAt: time(start), endedAt: time(start + minutes), outcome: outcome, requests: requests,
            first: context.0, last: context.1, tokens: tokens, answerChars: answerChars, parentAtStart: session?.0, parentAtEnd: session?.1, briefChars: briefChars)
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

    static func line(_ id: String, _ agents: String) -> String { #"{"id": "\#(id)", "does": "checks one build", "agents": {\#(agents)}}"# }

    var record: WorkRecord { WorkRecord(spend: spend.sorted { $0.at < $1.at }, runs: rows, readings: readings.map { $0.map(\.reading) }) }

    func estimate(_ takeoff: Takeoff) -> Estimate {
        Estimate(of: takeoff, files: NamedFiles(files), session: session, runs: runs, record: record, ran: ran, at: Self.now)
    }

    func text(_ takeoff: Takeoff) -> String {
        EstimateText.text(estimate(takeoff), accounts, hidden: [], readings: readings, askings: [], record: record,
                          words: TimeWords(timeZone: TimeZone(identifier: "Europe/London")!, now: Self.now), sessionWeek: .resets(ResetTime(Self.friday)))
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
