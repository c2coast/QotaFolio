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
    fileprivate(set) var state: State
    /// What it has taken so far, in the engine's unit of work.
    fileprivate(set) var units: Double
    /// False when a turn of it was not heard from its start, or is of a model with no price: it took more than `units`.
    fileprivate(set) var isHeardWhole: Bool
    fileprivate(set) var turns: [Run]

    var startedAt: Date { turns[0].startedAt }
    /// The last moment heard of it.
    var endedAt: Date { turns.last!.endedAt }
    /// When it is over. A pane says no end, nor does an agent whose last turn has none, so it is taken to run for an hour after that
    /// turn, or until its agent is asked for more. The work is cut by this moment while the piece runs and after, so nothing moves out of the work with time.
    fileprivate(set) var isOverAt: Date

    enum State: Sendable {
        /// Its last turn ended in an answer, or it is a pane that is over.
        case ended
        /// It is not over.
        case runs
        /// It was stopped, refused, or failed.
        case stopped
        /// It says no end, and was not heard of for an hour.
        case unheard
    }

    /// Whether it says what the next one like it takes.
    var teaches: Bool { state == .ended && isHeardWhole }

    /// Every piece of every agent on record, in the order they started.
    fileprivate static func all(_ runs: [Run], _ rows: [AgentRun], _ prices: ModelPrices, at now: Date) -> [WorkPiece] {
        let known = Dictionary(rows.map { ($0.agent, $0.dollars) }) { first, _ in first }
        return AgentTurns.all(runs).flatMap { agent in
            let asked = agent.messages.map { $0.first!.startedAt }
            return [WorkPiece(agent, agent.launch, isMessage: false, before: asked.first, or: known[agent.id], prices: prices, at: now)]
                + zip(agent.messages, asked.dropFirst().map(Optional.some) + [nil]).map { WorkPiece(agent, $0, isMessage: true, before: $1, or: nil, prices: prices, at: now) }
        }.compactMap(\.self).sorted { ($0.startedAt, $0.turns[0].turn) < ($1.startedAt, $1.turns[0].turn) }
    }

    /// Nil for a launch that is not on record, and for a model of no family that has a price.
    ///
    /// - `next`: when the agent's next piece began, by which this one is over.
    private init?(_ agent: AgentTurns, _ turns: ArraySlice<Run>, isMessage: Bool, before next: Date?, or known: Double?, prices: ModelPrices, at now: Date) {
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
        let saysNoEnd = agent.isPane || last.outcome == nil
        isOverAt = saysNoEnd ? min(last.endedAt.addingTimeInterval(PastAgents.paneIsOver), next ?? .distantFuture) : last.endedAt
        state = switch last.outcome {
        case _ where saysNoEnd && now < isOverAt: .runs
        case nil: .unheard
        case _? where agent.isPane: .ended
        case .answer?: .ended
        case .aborted?, .refusal?, .error?: .stopped
        case .unknown?: .unheard
        }
    }
}

/// The runs of a record, cut into pieces once for every estimate that is held against them.
struct WorkPieces: Sendable {
    let runs: [Run]
    let prices: ModelPrices
    /// In the order they started.
    let all: [WorkPiece]
    let now: Date

    /// - `rows`: they say what an agent took whose model has no price in the list.
    init(_ runs: [Run], _ rows: [AgentRun], at now: Date) {
        (self.runs, self.now, prices) = (runs, now, ModelPrices(runs, rows))
        all = WorkPiece.all(runs, rows, prices, at: now)
    }

    /// What turns took, by the model that made each. Nil when one of them is on a model with no price: it took something, and nothing says how much.
    func units(of turns: [Run]) -> EstimateAccount.Work? {
        var work: EstimateAccount.Work = [:]
        for turn in turns where turn.requests > 0 {
            guard let family = prices.family(of: turn.model), let units = prices.units(of: turn) else { return nil }
            work[family, default: 0] += units
        }
        return work
    }

    /// A piece as it is of a work that was said to be over at a moment. A pane is cut there: a turn that begins later is not of the work, and
    /// a pane whose last turn before it has ended is over with that turn, because nothing more of it can come.
    func cut(_ piece: WorkPiece, at overAt: Date) -> WorkPiece {
        guard piece.kind == .pane else { return piece }
        var piece = piece
        piece.turns = piece.turns.filter { $0.startedAt <= overAt }
        let units = piece.turns.map(prices.units), last = piece.turns.last!
        (piece.units, piece.isHeardWhole) = (units.reduce(0) { $0 + ($1 ?? 0) }, piece.turns.allSatisfy(\.whole) && !units.contains { $0 == nil })
        if last.outcome != nil {
            (piece.isOverAt, piece.state) = (last.endedAt, .ended)
        } else {
            piece.isOverAt = last.endedAt.addingTimeInterval(PastAgents.paneIsOver)
            piece.state = now < piece.isOverAt ? .runs : .unheard
        }
        return piece
    }
}
