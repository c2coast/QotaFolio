import Foundation

/// What this person's sessions do: how many requests they make while agents run, whether reports come back alone, and what one
/// request writes. A launch is as much of the session's own work as of its agents'.
struct SessionHabits: Sendable {
    /// Requests for each agent of a launch whose reports arrive alone, up to four agents. Nil when under five such launches
    /// are on record, and `assumed` stands in.
    let requests: Double?
    /// Whether most launches on record got their reports back together, as one.
    let isTogether: Bool
    /// Every turn of a main loop. Nil under five.
    let everyTurn: Turns?
    /// Those of each model and effort that has ten.
    private let turns: [Kind: Turns]
    /// The tokens of a brief, and of a report. Nil when none on record says its length.
    let brief: Double?, report: Double?

    /// The requests for each agent when the record cannot say. Measured on one record.
    static let assumed = 4.0
    /// The agents after which more bring no more requests: the session is awake anyway.
    static let mostAgents = 4.0
    /// The fewest turns of a model and effort that speak for it. Measured on one record: from its latest five, what a stretch of
    /// work took was said worse than from every turn, and from ten better.
    static let fewestTurns = 10

    private struct Kind: Hashable { let family: FanOut.Family, effort: FanOut.Effort }

    /// What one request does, over some turns of main loops.
    struct Turns: Sendable {
        /// The tokens that it writes to the cache, and says.
        let written: Double, output: Double, isHour: Bool
        /// How many tokens of it stay in the context: the middle, over the turns of two requests or more whose context no compaction
        /// cut. It is far less than `written`, because a cache that went cold is written again. Nil when there is no such turn.
        let grows: Double?

        /// `turns`: each with a request or more.
        init(_ turns: some Collection<Run>) {
            func sum(_ value: (Run) -> Int) -> Double { Double(turns.reduce(0) { $0 + value($1) }) }
            let made = sum(\.requests), hour = sum(\.tokens.written1h), minutes = sum(\.tokens.written5m)
            (written, output, isHour) = ((hour + minutes) / made, sum(\.tokens.output) / made, hour > minutes)
            grows = turns.filter { $0.requests > 1 && $0.last >= $0.first }.map { Double($0.last - $0.first) / Double($0.requests - 1) }.middle
        }
    }

    /// The turns that say what a request of such a session does: its own model's at its effort, or every one while those are few.
    func turns(like session: CallingSession) -> Turns? { turns[Kind(family: session.family, effort: session.effort)] ?? everyTurn }

    init(_ runs: [Run], _ past: PastAgents, _ prices: ModelPrices) {
        let loops = Set(runs.lazy.filter { $0.kind == .main || $0.kind == .pane }.map(\.agent))
        let stretches = Self.stretches(runs.filter { run in
            (run.kind == .subagent || run.kind == .teammate) && run.opened == .launch && run.saysParent && run.parent.map { $0 == run.conversation || loops.contains($0) } ?? false
        }), alone = stretches.filter(\.isAlone)
        requests = alone.count < Ladder.fewest ? nil : alone.map { Double($0.requests) / min(Double($0.agents), Self.mostAgents) }.middle
        isTogether = stretches.count >= Ladder.fewest && 2 * (stretches.count - alone.count) > stretches.count

        let main = runs.filter { $0.kind == .main && $0.requests > 0 }
        everyTurn = main.count < Ladder.fewest ? nil : Turns(main)
        turns = Dictionary(grouping: main) { run in
            prices.family(of: run.model).flatMap { family in run.effort.flatMap(FanOut.Effort.init).map { Kind(family: family, effort: $0) } }
        }.reduce(into: [:]) { cells, cell in
            if let kind = cell.key, cell.value.count >= Self.fewestTurns { cells[kind] = Turns(cell.value) }
        }

        // A text's characters over four are its tokens.
        let shapes = past.launches.compactMap(\.shape)
        brief = shapes.compactMap { $0.briefChars.map(Double.init) }.middle.map { $0 / 4 }
        report = shapes.compactMap { $0.answerChars.map(Double.init) }.middle.map { $0 / 4 }
    }

    /// Agents of one loop that were out at the same time, whose reports all arrived alone or all together. `fewest` and
    /// `most` are the loop's requests when the first began and when the last ended.
    private struct Stretch {
        let loop: String, isAlone: Bool
        var fewest: Int, most: Int, until: Date, agents: Int

        /// The requests that the loop made meanwhile, with the one that read the last report.
        var requests: Int { most - fewest + 1 }
    }

    /// The requests that one loop made while these turns of its agents ran, and how many stretches they were. Nil when one of them
    /// does not say the loop's count. `turns`: of launches, and of messages to those agents.
    static func requests(around turns: [Run]) -> (made: Int, stretches: Int)? {
        guard turns.allSatisfy(\.saysParent) else { return nil }
        let stretches = stretches(turns)
        return (stretches.reduce(0) { $0 + $1.requests }, stretches.count)
    }

    /// The stretches of these turns of agents, each of which says its loop's count. A workflow's agents wake nobody, so they are in
    /// none. Two copies of the mod each count a loop's requests from 0, so agents share a stretch when they overlap in the counts
    /// and in time.
    private static func stretches(_ launches: [Run]) -> [Stretch] {
        var byLoop: [String: [Stretch]] = [:]
        for run in launches.sorted(by: { ($0.startedAt, $0.turn) < ($1.startedAt, $1.turn) }) {
            let loop = run.parent!, start = run.parentAtStart!, end = max(start, run.parentAtEnd!)
            let isAlone = run.background == true || end > start
            let same = byLoop[loop, default: []].firstIndex {
                $0.isAlone == isAlone && run.startedAt <= $0.until && start <= $0.most && end >= $0.fewest
            }
            if let same {
                var stretch = byLoop[loop]![same]
                (stretch.fewest, stretch.most) = (min(stretch.fewest, start), max(stretch.most, end))
                (stretch.until, stretch.agents) = (max(stretch.until, run.endedAt), stretch.agents + 1)
                byLoop[loop]![same] = stretch
            } else {
                byLoop[loop, default: []].append(Stretch(loop: loop, isAlone: isAlone, fewest: start, most: end, until: run.endedAt, agents: 1))
            }
        }
        return byLoop.keys.sorted().flatMap { byLoop[$0]! }
    }
}

private extension Run {
    /// Whether it says its loop's requests at its start and at its end.
    var saysParent: Bool { parent != nil && parentAtStart != nil && parentAtEnd != nil }
}
