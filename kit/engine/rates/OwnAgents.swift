import Foundation

/// What past agents of a type launched themselves. A size is of an agent's own turns, so whoever lays out the work has to know which types
/// launch others. It is said and in no figure: on one record, adding each type's usual share brought a whole no nearer.
struct OwnAgents: Sendable {
    /// How many are looked at, the latest fifty of the type on any model, and how many of them launched any.
    let agents: Int, launching: Int
    /// What all that they launched took, at any depth, over what they took.
    let times: Double

    /// Nil when fewer than ten of the type are on record.
    init?(of type: String, arePanes: Bool, _ past: PastAgents, _ runs: [Run], _ prices: ModelPrices) {
        let latest = past.agents.filter { $0.launch.type == type && $0.isPane == arePanes }.suffix(UsualAgent.most)
        guard latest.count >= UsualAgent.enough else { return nil }
        var took: [String: Double] = [:], launched: [String: Set<String>] = [:]
        for run in runs where run.kind != .main && run.kind != .pane {
            took[run.agent, default: 0] += prices.units(of: run) ?? 0
            if let parent = run.parent { launched[parent, default: []].insert(run.agent) }
        }
        var beneath = 0.0, next = latest.flatMap { launched[$0.id] ?? [] }, seen: Set<String> = []
        while let agent = next.popLast() {
            guard seen.insert(agent).inserted else { continue }
            beneath += took[agent] ?? 0
            next += launched[agent] ?? []
        }
        let own = latest.reduce(0) { $0 + $1.launch.units }
        (agents, launching, times) = (latest.count, latest.count { launched[$0.id] != nil }, own > 0 ? beneath / own : 0)
    }
}
