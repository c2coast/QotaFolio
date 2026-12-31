import Foundation

/// What this person's sessions do while agents run: how many requests they make, whether reports come back alone, and what
/// one request writes. A launch is as much of the session's own work as of its agents'.
struct SessionHabits: Sendable {
    /// Requests for each agent of a launch whose reports arrive alone, up to four agents. Nil when under five such launches
    /// are on record, and `assumed` stands in.
    let requests: Double?
    /// Whether most launches on record got their reports back together, as one.
    let isTogether: Bool
    /// The tokens one request of a session writes to the cache, and says. Nil under five turns.
    let request: (written: Double, output: Double, isHour: Bool)?
    /// The tokens of a brief, and of a report. Nil when none on record says its length.
    let brief: Double?, report: Double?

    /// The requests for each agent when the record cannot say. Measured on one record.
    static let assumed = 4.0
    /// The agents after which more bring no more requests: the session is awake anyway.
    static let mostAgents = 4.0

    init(_ runs: [Run], _ past: PastAgents) {
        let stretches = Self.stretches(runs), alone = stretches.filter(\.isAlone)
        requests = alone.count < Ladder.fewest ? nil : alone.map { Double($0.most - $0.fewest + 1) / min(Double($0.agents), Self.mostAgents) }.middle
        isTogether = stretches.count >= Ladder.fewest && 2 * (stretches.count - alone.count) > stretches.count

        let turns = runs.filter { $0.kind == .main && $0.requests > 0 }
        func sum(_ value: (Run) -> Int) -> Double { Double(turns.reduce(0) { $0 + value($1) }) }
        let made = sum(\.requests), hour = sum(\.tokens.written1h), minutes = sum(\.tokens.written5m)
        request = turns.count < Ladder.fewest ? nil : ((hour + minutes) / made, sum(\.tokens.output) / made, hour > minutes)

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
    }

    /// The stretches of every session and pane. A workflow's agents wake nobody, so they are in none. Two copies of the mod
    /// each count a loop's requests from 0, so agents share a stretch when they overlap in the counts and in time.
    private static func stretches(_ runs: [Run]) -> [Stretch] {
        let loops = Set(runs.lazy.filter { $0.kind == .main || $0.kind == .pane }.map(\.agent))
        let launches = runs.filter { run in
            (run.kind == .subagent || run.kind == .teammate) && run.opened == .launch && run.parentAtStart != nil && run.parentAtEnd != nil
                && run.parent.map { $0 == run.conversation || loops.contains($0) } ?? false
        }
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
