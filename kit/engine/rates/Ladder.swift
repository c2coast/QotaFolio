import Foundation

/// The ladder: how one agent of a line is sized from this person's own record. Before any agent of the line has ended it is the
/// usual agent of the line's model, effort and type. Once some have, one more is mostly what those took, and `oneMore` weighs
/// the two. This is the one place that chooses between kinds of evidence, so a new kind is an answer here.
struct Ladder: Sendable {
    private let past: PastAgents
    private let evidence: [Asked.Work: [FanOut.Family: Evidence]]
    /// Which stretch of work each agent was launched in, for those whose launcher is on record.
    private let stretch: [String: Int]

    init(_ past: PastAgents) {
        self.past = past
        evidence = [.launch: past.launches, .pane: past.panes, .message: past.messages].mapValues { work in
            Dictionary(grouping: work, by: \.family).mapValues(Evidence.init)
        }
        stretch = Dictionary(uniqueKeysWithValues: PastBody.stretches(of: past.agents).enumerated().flatMap { place, one in one.agents.map { ($0.agent, place) } })
    }

    /// The fewest past agents that say anything of the next one.
    static let fewest = 5
    /// How many agents of a line that ended weigh as much as all that was said of the line before any of them did. After
    /// the first it is nine to one.
    static let saidBefore = 1.0 / 9

    /// What is asked of the ladder: one agent of these.
    struct Asked: Hashable {
        let family: FanOut.Family, effort: FanOut.Effort, type: String?
        let of: Work
        /// The fewest minutes that a past agent ran to count here.
        var shortest = 0.0

        /// Which past work is like it: an agent's launch, a pane, or a message to an agent that had reported.
        enum Work: Sendable { case launch, pane, message }
    }

    /// The usual agent of these. Nil when too few are on record.
    func usual(_ asked: Asked) -> UsualAgent? {
        alike(asked).flatMap { UsualAgent($0, effort: asked.effort, type: asked.type) }
    }

    private func alike(_ asked: Asked) -> Evidence? {
        guard let alike = evidence[asked.of]?[asked.family], asked.shortest > 0 else { return evidence[asked.of]?[asked.family] }
        return Evidence(alike.all.ended(Cells.always).filter { $0.minutes >= asked.shortest })
    }

    /// One stretch of work that much of a figure hangs on: how many of the agents came from it.
    struct OneStretch: Sendable {
        let agents: Int, of: Int
        /// The type that it was counted in alone. Nil when it was counted in agents of any.
        var type: String?
    }

    /// The stretch that holds two fifths or more of the agents that the usual one mostly stands on: from ten of the line's type at the effort
    /// on those of the type, and else all at the effort. Nil where that leans on another effort, and for panes and messages.
    func oneStretch(behind asked: Asked) -> OneStretch? {
        guard asked.of == .launch, let cells = alike(asked)?.all else { return nil }
        if let type = asked.type {
            let ofType = cells.ended(of: type, at: asked.effort, Cells.always).suffix(UsualAgent.most)
            if ofType.count >= UsualAgent.enough { return oneStretch(among: ofType).map { OneStretch(agents: $0.agents, of: $0.of, type: type) } }
        }
        return oneStretch(among: cells.ended(at: asked.effort, Cells.always).suffix(UsualAgent.most))
    }

    /// Nil for fewer than ten agents, who are no mean by themselves.
    func oneStretch(among agents: some Collection<PastWork>) -> OneStretch? {
        let most = Dictionary(grouping: agents.compactMap { stretch[$0.agent] }) { $0 }.values.map(\.count).max() ?? 0
        return agents.count >= UsualAgent.enough && 5 * most >= 2 * agents.count ? OneStretch(agents: most, of: agents.count) : nil
    }

    /// The past agents that a usual one is shown by, the latest fifty in the order they ended.
    struct Shown: Sendable {
        let agents: [PastWork], alike: Alike
        /// What they have in common besides the model: the type at the effort, the effort alone, or neither.
        enum Alike: Sendable { case type, effort, model }
    }

    /// Those of the type at the effort, or while they are fewer than five all at the effort, or else all of the model. Nil when they are too few too.
    func shown(_ asked: Asked) -> Shown? {
        alike(asked).flatMap { Self.shown($0.all, asked.effort, asked.type) }
    }

    private static func shown(_ cells: Cells, _ effort: FanOut.Effort, _ type: String?) -> Shown? {
        let ofType = type.map { cells.ended(of: $0, at: effort, Cells.always) } ?? []
        return [(ofType, Shown.Alike.type), (cells.ended(at: effort, Cells.always), .effort), (cells.ended(Cells.always), .model)]
            .first { $0.0.count >= fewest }.map { Shown(agents: Array($0.0.suffix(UsualAgent.most)), alike: $0.1) }
    }

    /// One more agent of a line after `ran` of its agents ended and took `took` together, in the engine's unit of work.
    ///
    /// - `said`: what one was said to take before any did, with its size and what it is given beside. What they took holds all that
    ///   each was given, so nothing is added to it. Nil when nothing sized one, and the answer is nil only when none ended either.
    static func oneMore(after ran: Int, took: Double, said: Double?) -> Double? {
        guard let said else { return ran == 0 ? nil : took / Double(ran) }
        return ran == 0 ? said : (took + saidBefore * said) / (Double(ran) + saidBefore)
    }

    /// How many requests the usual agent of a session's own model and effort makes, which a session is taken to make for the same work.
    struct Requests: Sendable {
        let count: Double
        /// What the number stands on: the agents that say their requests. And how many ended at the effort in all, of the latest fifty.
        let stands: UsualAgent.Stands, ended: Int
        /// Whether they are of agents of every model, because too few of the session's say theirs.
        let isEveryModel: Bool
    }

    /// Nil when too few agents of any model say theirs.
    func requests(like session: CallingSession) -> Requests? {
        sayingRequests(like: session).flatMap { launches, isEveryModel in
            UsualAgent(launches, effort: session.effort, type: nil).flatMap { usual in
                usual.shape.map { Requests(count: $0.requests, stands: usual.shapeStands!, ended: usual.stands.own, isEveryModel: isEveryModel) }
            }
        }
    }

    /// The past agents that such a session's requests are shown by, by the rule of `shown`, among those that say theirs. `areLatest`: whether
    /// no later one is left out because it does not.
    func shownByRequests(like session: CallingSession) -> (shown: Shown, areLatest: Bool)? {
        sayingRequests(like: session).flatMap { launches, _ in
            Self.shown(launches.shaped, session.effort, nil).map { shown in
                let all = shown.alike == .effort ? launches.all.ended(at: session.effort, Cells.always) : launches.all.ended(Cells.always)
                return (shown, all.suffix(shown.agents.count).allSatisfy { $0.shape != nil })
            }
        }
    }

    /// The launches that such a session's requests are said by: those of its model, or of every model while fewer than five of it say theirs.
    private func sayingRequests(like session: CallingSession) -> (launches: Evidence, isEveryModel: Bool)? {
        func areEnough(_ launches: Evidence) -> Bool { launches.shaped.ended(Cells.always).count >= Self.fewest }
        if let own = evidence[.launch]?[session.family], areEnough(own) { return (own, false) }
        let every = Evidence(past.launches)
        return areEnough(every) ? (every, true) : nil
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

    /// What the usual agents would have said of past agents together, from only the launches that ended within `time`. Nil when
    /// it could not have sized one of them.
    func said(of agents: [PastWork], endedIn time: Range<Date>) -> Double? {
        var sum = 0.0
        for agent in agents {
            guard let one = evidence[.launch]?[agent.family].flatMap({ UsualAgent.units(like: agent, in: $0.all, ended: time) }) else { return nil }
            sum += one
        }
        return sum
    }
}
