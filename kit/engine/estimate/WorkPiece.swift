import Foundation

/// A piece of the work of an estimate as the record has it now, ended or not: an agent's launch, a pane, or what one message
/// asked. `AgentTurns` cuts it.
struct WorkPiece: Sendable, Equatable {
    let agent: String
    let isMessage: Bool
    let family: FanOut.Family, effort: FanOut.Effort?, type: String?
    /// In a layout's words. A teammate in its lead's process is a `subagent` there.
    let kind: Takeoff.Kind
    /// The loop that launched the agent.
    let parent: String?
    let state: State
    /// What it has taken so far, in the engine's unit of work.
    let units: Double
    /// False when a turn of it was not heard from its start, or is of a model with no price: it took more than `units`.
    let isHeardWhole: Bool
    let turns: [Run]

    var startedAt: Date { turns[0].startedAt }
    /// The last moment heard of it.
    var endedAt: Date { turns.last!.endedAt }

    enum State: Sendable {
        /// Its last turn ended in an answer, or a pane was quiet for an hour.
        case ended
        /// It has not ended, and was heard of in the last hour.
        case runs
        /// It was stopped, refused, or failed.
        case stopped
        /// It says no end, and was not heard of for an hour.
        case unheard
    }

    /// Whether it says what the next one like it takes.
    var teaches: Bool { state == .ended && isHeardWhole }

    /// Every piece of every agent on record, in the order they started.
    ///
    /// - `rows`: they say what an agent took whose model has no price in the list.
    static func all(_ runs: [Run], _ rows: [AgentRun], at now: Date) -> [WorkPiece] {
        let prices = ModelPrices(runs, rows), known = Dictionary(rows.map { ($0.agent, $0.dollars) }) { first, _ in first }
        return AgentTurns.all(runs).flatMap { agent in
            [WorkPiece(agent, agent.launch, isMessage: false, or: known[agent.id], prices: prices, at: now)]
                + agent.messages.map { WorkPiece(agent, $0, isMessage: true, or: nil, prices: prices, at: now) }
        }.compactMap(\.self).sorted { ($0.startedAt, $0.turns[0].turn) < ($1.startedAt, $1.turns[0].turn) }
    }

    /// Nil for a launch that is not on record, and for a model of no family that has a price.
    private init?(_ agent: AgentTurns, _ turns: ArraySlice<Run>, isMessage: Bool, or known: Double?, prices: ModelPrices, at now: Date) {
        guard let first = turns.first, let last = turns.last, let family = prices.family(of: first.model) else { return nil }
        let priced = PastAgents.work(turns, prices: prices, or: known)
        (self.agent, self.isMessage, self.family, self.turns) = (agent.id, isMessage, family, Array(turns))
        (effort, type, parent) = (first.effort.flatMap(FanOut.Effort.init), first.type, agent.first.parent)
        kind = switch agent.first.kind {
        case .workflow: .workflow
        case .pane: .pane
        case .main, .subagent, .teammate, .unknown: .subagent
        }
        units = priced?.units ?? turns.reduce(0) { $0 + (prices.units(of: $1) ?? 0) }
        isHeardWhole = priced != nil && turns.allSatisfy(\.whole)
        // Only the last thing an agent did can still go on.
        let isLast = last.turn == (agent.messages.last ?? agent.launch).last?.turn
        let isRecent = isLast && now.timeIntervalSince(last.endedAt) < PastAgents.paneIsOver
        state = switch last.outcome {
        case nil: isRecent ? .runs : .unheard
        case _? where agent.isPane: isRecent ? .runs : .ended
        case .answer?: .ended
        case .aborted?, .refusal?, .error?: .stopped
        case .unknown?: .unheard
        }
    }
}
