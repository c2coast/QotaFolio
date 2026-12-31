import Foundation

/// A past body of work: what one lead launched until ten quiet minutes. A lead is a session's main loop or a pane. It is
/// the past's nearest thing to a layout, so what past bodies took over what would have been said of them is what an
/// estimate learns from.
///
/// Its agents are past agents whose launch the table `run` says. An agent that another agent launched is in no body, nor
/// is a pane, nor an agent of `agentRun` alone, which does not say who launched it. An agent's end is the end of its launch
/// work, whatever it was asked later.
struct PastBody: Sendable {
    /// In the order they started.
    private(set) var agents: [PastWork]
    /// Whether an agent is the lead. No body has one, and a stretch or one of the score's launches may.
    let isNested: Bool
    /// The first agent's id, which orders two that ended at once.
    private let first: String
    private(set) var endedAt: Date

    var startedAt: Date { agents[0].startedAt }
    var took: Double { agents.reduce(0) { $0 + $1.units } }

    /// How long after the last end so far an agent may start and still be of the body. A body counts as past once it has been
    /// quiet as long.
    static let quiet: TimeInterval = 600

    private init(_ agent: PastAgent) {
        (agents, isNested, first, endedAt) = ([agent.launch], agent.isNested, agent.id, agent.launch.endedAt)
    }

    static func bodies(of past: PastAgents) -> [PastBody] { stretches(of: past.agents.filter { !$0.isNested }) }

    /// The stretches of work that these agents were: what one loop, a session or an agent, launched until ten quiet minutes. A body is the
    /// stretch of a lead.
    static func stretches(of agents: [PastAgent]) -> [PastBody] {
        cut(agents) { stretch, next in next.startedAt.timeIntervalSince(stretch.endedAt) > quiet }
    }

    /// Each lead's launches in the order they started, cut before each that opens the next piece. By their end, oldest first.
    static func cut(_ agents: [PastAgent], where opens: (_ sofar: PastBody, _ next: PastWork) -> Bool) -> [PastBody] {
        var bodies: [PastBody] = []
        for launched in Dictionary(grouping: agents.filter { !$0.isPane && $0.parent != nil }, by: \.parent).values {
            let first = bodies.endIndex
            for agent in launched.sorted(by: { ($0.launch.startedAt, $0.id) < ($1.launch.startedAt, $1.id) }) {
                let last = bodies.endIndex - 1
                if last < first || opens(bodies[last], agent.launch) {
                    bodies.append(PastBody(agent))
                } else {
                    bodies[last].agents.append(agent.launch)
                    bodies[last].endedAt = max(bodies[last].endedAt, agent.launch.endedAt)
                }
            }
        }
        return bodies.sorted { ($0.endedAt, $0.first) < ($1.endedAt, $1.first) }
    }
}
