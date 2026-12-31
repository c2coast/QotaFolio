import Foundation

/// The ladder: every way to size one agent of a line from this person's own record, the best evidence first. A line takes
/// the first rung that exists for it, and this is the one place that chooses. A new rung is a case of `Rung` and its answer.
struct Ladder: Sendable {
    private let past: PastAgents
    private let evidence: [Asked.Work: [FanOut.Family: Evidence]]

    init(_ past: PastAgents) {
        self.past = past
        evidence = [.launch: past.launches, .pane: past.panes, .message: past.messages].mapValues { work in
            Dictionary(grouping: work, by: \.family).mapValues(Evidence.init)
        }
    }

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
        return UsualAgent(Evidence(shaped), effort: session.effort, type: nil, units: { $0.shape!.units(on: session.family, at: price) }).map { ($0, true) }
    }

    /// What the usual agent of these took, and what the same tokens would take on another model at its price. It stands on those
    /// that say their tokens, and is nil when fewer than five do.
    func sameTokens(_ asked: Asked, on family: FanOut.Family, at price: ListPrice) -> (here: Double, there: Double)? {
        guard let shaped = evidence[asked.of]?[asked.family]?.shaped else { return nil }
        let alike = Evidence(shaped.ended(Cells.always).filter { $0.minutes >= asked.shortest })
        guard let here = UsualAgent(alike, effort: asked.effort, type: asked.type),
              let there = UsualAgent(alike, effort: asked.effort, type: asked.type, units: { $0.shape!.units(on: family, at: price) }) else { return nil }
        return (here.units, there.units)
    }

    /// What the rung `kind` would have said of past agents together, from only the launches that ended within `time`. Nil when
    /// it could not have sized one of them. No agent of a past body stands on the rung `ran`: that is for a line under way.
    func said(of agents: [PastWork], endedIn time: Range<Date>) -> Double? {
        var sum = 0.0
        for agent in agents {
            guard let one = evidence[.launch]?[agent.family].flatMap({ UsualAgent.units(like: agent, in: $0.all, ended: time) }) else { return nil }
            sum += one
        }
        return sum
    }

    private func answer(_ rung: Rung, _ asked: Asked) -> One? {
        switch rung {
        case .ran:
            let ids = Set(asked.ran)
            let took = past.agents.filter { ids.contains($0.id) }.map(\.launch.units)
            guard !took.isEmpty else { return nil }
            return One(ran: took.count, took: took.reduce(0, +), usual: answer(.kind, asked)?.usual)
        case .kind:
            guard var alike = evidence[asked.of]?[asked.family] else { return nil }
            if asked.shortest > 0 { alike = Evidence(alike.all.ended(Cells.always).filter { $0.minutes >= asked.shortest }) }
            return UsualAgent(alike, effort: asked.effort, type: asked.type).map { One(ran: 0, took: 0, usual: $0) }
        }
    }
}
