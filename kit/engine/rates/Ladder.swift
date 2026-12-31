import Foundation

/// The ladder: every way to size one agent of a line from this person's own record, the best evidence first. A line takes
/// the first rung that exists for it, and this is the one place that chooses. A new rung is a case of `Rung` and its answer.
struct Ladder {
    let past: PastAgents

    enum Rung: CaseIterable {
        /// Agents of this very line that have ended.
        case ran
        /// The usual agent of the line's model, effort and type.
        case kind
    }

    /// The fewest past agents that say anything of the next one.
    static let fewest = 5
    /// How many agents of a line that ended weigh as much as all that was said of the line before any of them did. After
    /// the first it is nine to one.
    static let saidBefore = 1.0 / 9

    /// What is asked of the ladder: one agent of these.
    struct Asked {
        let family: FanOut.Family, effort: FanOut.Effort, type: String?
        let of: Work
        /// The fewest minutes that a past agent ran to count here.
        var shortest = 0.0
        /// The ids of the line's agents that have ended.
        var ran: [String] = []

        /// Which past work is like it: an agent's launch, a pane, or a message to an agent that had reported.
        enum Work: Sendable { case launch, pane, message }
    }

    /// What one agent of a line stands on.
    struct One {
        /// How many agents of the line, and what they took together. Zero on the rung `kind`.
        let ran: Int, took: Double
        /// The usual agent it is worked out from, or that it still leans on. Nil when too few are on record, and then `ran`
        /// is above zero.
        let usual: UsualAgent?

        /// One agent, in the engine's unit of work.
        ///
        /// - `whole`: one agent of the line worked out from a usual one: its size and what it is given beside.
        func units(_ whole: (UsualAgent) -> Double) -> Double {
            guard let usual else { return took / Double(ran) }
            // What they took holds all that each was given, so nothing is added to it.
            return ran == 0 ? whole(usual) : (took + Ladder.saidBefore * whole(usual)) / (Double(ran) + Ladder.saidBefore)
        }
    }

    /// One agent, on the first rung that exists. Nil when none does.
    func one(_ asked: Asked) -> One? {
        for rung in Rung.allCases {
            if let one = answer(rung, asked) { return one }
        }
        return nil
    }

    /// The usual agent that one job of a session's own work is taken as: of the session's model, or of every model, its tokens
    /// at the price of the session's, when too few of its own say their requests. Nil when too few of any do.
    func job(for session: CallingSession, at price: ListPrice) -> (usual: UsualAgent, isEveryModel: Bool)? {
        let shaped = past.launches.filter { $0.shape != nil }
        if shaped.count(where: { $0.family == session.family }) >= Self.fewest,
           let one = answer(.kind, Asked(family: session.family, effort: session.effort, type: nil, of: .launch)), let usual = one.usual {
            return (usual, false)
        }
        return UsualAgent(shaped, effort: session.effort, type: nil, units: { work in
            work.shape!.turns.reduce(0) { $0 + price.dollars(for: $1.tokens) * (session.family == .haiku ? ListPrice.tallHaikuRise($1) : 1) }
        }).map { ($0, true) }
    }

    private func answer(_ rung: Rung, _ asked: Asked) -> One? {
        switch rung {
        case .ran:
            let ids = Set(asked.ran)
            let took = past.agents.filter { ids.contains($0.id) }.map(\.launch.units)
            guard !took.isEmpty else { return nil }
            return One(ran: took.count, took: took.reduce(0, +), usual: answer(.kind, asked)?.usual)
        case .kind:
            let alike = switch asked.of {
            case .launch: past.launches
            case .pane: past.panes
            case .message: past.messages
            }
            return UsualAgent(alike.filter { $0.family == asked.family && $0.minutes >= asked.shortest }, effort: asked.effort, type: asked.type)
                .map { One(ran: 0, took: 0, usual: $0) }
        }
    }
}
