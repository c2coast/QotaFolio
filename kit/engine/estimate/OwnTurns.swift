import Foundation

/// What the session's own turns took while the agents that it launched ran: its requests, by the rule that they were estimated by, each at
/// the mean of the loop's turns that overlap the work.
struct OwnTurns {
    /// The requests while agents ran.
    let requests: Int
    let work: EstimateAccount.Work

    /// Nil when the runs do not say it: with a pane among the lines, whose turns do not say the loop's count, when an agent that ended does
    /// not say it, when none ran, when no turn of the loop is on record, and when one of them is on a model with no price: it took something, and
    /// nothing says how much.
    init?(_ work: EstimateWork, _ record: WorkPieces) {
        guard !work.kept.lines.contains(where: { $0.agents?.kind == .pane }) else { return nil }
        let pieces = (work.ofLine.joined() + work.inNoPart).filter { $0.parent == work.loop }, end = pieces.map(\.endedAt).max()
        let workflows = Set(pieces.filter { $0.kind == .workflow }.map { $0.turns[0].workflow }).count
        // A pane that nobody laid out says no count either.
        guard let end, let stretches = SessionHabits.requests(around: pieces.filter { $0.kind != .workflow && $0.state == .ended }.map { $0.turns[0] }) else { return nil }
        let turns = record.runs.filter { $0.agent == work.loop && $0.endedAt >= work.kept.at && $0.startedAt <= end }
        let made = turns.reduce(0) { $0 + $1.requests }
        guard made > 0, stretches.stretches + workflows > 0, let units = record.units(of: turns) else { return nil }
        // Each stretch has one more, the request that launched it, and a workflow has that one and the one it wakes the session for.
        let all = Double(stretches.made + stretches.stretches + 2 * workflows) / Double(made)
        requests = stretches.made + workflows
        self.work = units.mapValues { $0 * all }
    }
}
