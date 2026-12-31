import Foundation

/// One piece of an agent's work that has ended, as the ladder compares it: a launch until its report, a pane's whole life,
/// or what one later message asked.
struct PastWork: Sendable {
    /// The model as Claude Code names it.
    let model: String
    let family: FanOut.Family
    let effort: FanOut.Effort?
    let type: String?
    let startedAt: Date, endedAt: Date
    /// What it took, in the engine's unit of work.
    let units: Double
    /// What the table `run` says of it. Nil for a row of `agentRun`, which says its dollars and its time alone.
    let shape: Shape?

    var minutes: Double { endedAt.timeIntervalSince(startedAt) / 60 }

    struct Shape: Sendable {
        let requests: Double
        /// The tokens of context at its first request, and how many more there were at its last.
        let first: Double, growth: Double
        let turns: [Run]
        let briefChars: Int?, answerChars: Int?

        /// What its tokens take at the price of a model, with Haiku's dearer requests counted as such.
        func units(on family: FanOut.Family, at price: ListPrice) -> Double {
            turns.reduce(0) { $0 + price.dollars(for: $1.tokens) * (family == .haiku ? ListPrice.tallHaikuRise($1) : 1) }
        }
    }
}

/// An agent that ended: its launch and what it was asked later.
struct PastAgent: Sendable {
    let id: String
    let isPane: Bool
    /// The loop that launched it. Nil for a row of `agentRun`, which does not say.
    let parent: String?
    /// Whether another agent launched it, and not a session.
    let isNested: Bool
    let launch: PastWork
    /// Oldest first. Nil when a model it used has no price, so what later messages took is not known.
    let messages: [PastWork]?
}

/// Every agent on record that has ended with an answer: the evidence that a line of a layout is sized by.
///
/// The table `run` says an agent's turns. An agent counts when its first turn was heard whole, was opened by its launch and
/// ended in an answer. Its launch is every turn before the first that a message opened, so a turn that the notice of its own
/// agent opened is in it. A pane is a process of its own and never ends in so many words: it counts, with all its turns,
/// an hour after the last of them ended.
///
/// `agentRun`, the older table, gives an agent's dollars and time. It counts for an agent that `run` does not hold, because
/// on the day the engine arrives `run` is empty and `agentRun` holds a month, and for the dollars of an agent whose model
/// has no price in the list yet, which are Claude Code's own.
struct PastAgents: Sendable {
    /// In the order they ended.
    let agents: [PastAgent]

    init(_ runs: [Run], _ rows: [AgentRun], prices: ModelPrices, at now: Date) {
        let kinds: [Run.Kind] = [.subagent, .workflow, .teammate, .pane]
        let byAgent = Dictionary(grouping: runs.filter { kinds.contains($0.kind) }, by: \.agent)
        let loops = Set(runs.lazy.filter { $0.kind == .main || $0.kind == .pane }.map(\.agent))
        let row = Dictionary(rows.map { ($0.agent, $0) }) { first, _ in first }
        var agents = byAgent.compactMap { id, turns in
            Self.agent(id, turns.sorted { ($0.startedAt, $0.turn) < ($1.startedAt, $1.turn) }, row: row[id], loops: loops, prices: prices, at: now)
        }
        for row in rows where byAgent[row.agent] == nil {
            guard let family = prices.family(of: row.model) else { continue }
            let launch = PastWork(model: row.model, family: family, effort: row.effort.flatMap(FanOut.Effort.init), type: nil,
                                  startedAt: row.startedAt, endedAt: row.endedAt, units: row.dollars, shape: nil)
            agents.append(PastAgent(id: row.agent, isPane: false, parent: nil, isNested: false, launch: launch, messages: nil))
        }
        self.agents = agents.sorted { ($0.launch.endedAt, $0.id) < ($1.launch.endedAt, $1.id) }
    }

    private static func agent(_ id: String, _ turns: [Run], row: AgentRun?, loops: Set<String>, prices: ModelPrices, at now: Date) -> PastAgent? {
        let first = turns[0], last = turns.last!, isPane = first.kind == .pane
        let counts = isPane
            ? last.outcome != nil && now.timeIntervalSince(last.endedAt) >= 3600
            : first.opened == .launch && first.whole && first.outcome == .answer
        guard counts else { return nil }
        let messages = isPane ? [] : turns.indices.filter { turns[$0].opened == .message }
        let launch = turns[..<(messages.first ?? turns.endIndex)]
        guard let work = work(launch, prices: prices, or: row?.dollars) else { return nil }
        let later = zip(messages, messages.dropFirst() + [turns.endIndex]).map { Self.work(turns[$0..<$1], prices: prices) }
        return PastAgent(id: id, isPane: isPane, parent: first.parent, isNested: first.parent.map { $0 != first.conversation && !loops.contains($0) } ?? false,
                         launch: work, messages: later.contains { $0 == nil } ? nil : later.compactMap(\.self))
    }

    /// Turns that followed each other, as one piece of work. `known`: what it took, when the list cannot say.
    private static func work(_ turns: ArraySlice<Run>, prices: ModelPrices, or known: Double? = nil) -> PastWork? {
        let units = turns.map(prices.units)
        guard let first = turns.first, let last = turns.last, let family = prices.family(of: first.model),
              let sum = units.contains(where: { $0 == nil }) ? known : units.reduce(0, { $0 + $1! }) else { return nil }
        return PastWork(
            model: first.model, family: family, effort: first.effort.flatMap(FanOut.Effort.init), type: first.type,
            startedAt: first.startedAt, endedAt: last.endedAt, units: sum,
            shape: PastWork.Shape(requests: Double(turns.reduce(0) { $0 + $1.requests }), first: Double(first.first), growth: Double(last.last - first.first),
                                  turns: Array(turns), briefChars: first.briefChars, answerChars: turns.compactMap(\.answerChars).last))
    }
}

extension PastAgents {
    /// Every launch but a pane's, and every pane.
    var launches: [PastWork] { agents.filter { !$0.isPane }.map(\.launch) }
    var panes: [PastWork] { agents.filter(\.isPane).map(\.launch) }
    /// What each later message asked, in the order they ended.
    var messages: [PastWork] { agents.flatMap { $0.messages ?? [] }.sorted { $0.endedAt < $1.endedAt } }

    /// What later messages took of what the launches took, over every agent whose turns are on record. Nil under five.
    var laterRate: Double? {
        let known = agents.filter { !$0.isPane && $0.launch.shape != nil && $0.messages != nil }
        guard known.count >= Ladder.fewest else { return nil }
        let launched = known.reduce(0) { $0 + $1.launch.units }
        return launched > 0 ? known.reduce(0) { $0 + $1.messages!.reduce(0) { $0 + $1.units } } / launched : nil
    }

    /// What the agents that agents launched took, over what the agents of sessions took themselves.
    var nestedShare: Double {
        let known = agents.filter { !$0.isPane && $0.launch.shape != nil }
        func sum(nested: Bool) -> Double { known.reduce(0) { $1.isNested == nested ? $0 + $1.launch.units : $0 } }
        return sum(nested: false) > 0 ? sum(nested: true) / sum(nested: false) : 0
    }
}
