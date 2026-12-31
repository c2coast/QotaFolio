import Foundation

/// The ladder: how one agent of a line is sized from this person's own record. Before any agent of the line has ended it is the
/// usual agent of the line's model, effort and type. Once some have, one more is mostly what those took, and `oneMore` weighs
/// the two. This is the one place that chooses between kinds of evidence, so a new kind is an answer here.
struct Ladder: Sendable {
    private let past: PastAgents
    private let evidence: [Asked.Work: [FanOut.Family: Evidence]]

    init(_ past: PastAgents) {
        self.past = past
        evidence = [.launch: past.launches, .pane: past.panes, .message: past.messages].mapValues { work in
            Dictionary(grouping: work, by: \.family).mapValues(Evidence.init)
        }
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

        /// Which past work is like it: an agent's launch, a pane, or a message to an agent that had reported.
        enum Work: Sendable { case launch, pane, message }
    }

    /// The usual agent of these. Nil when too few are on record.
    func usual(_ asked: Asked) -> UsualAgent? {
        guard var alike = evidence[asked.of]?[asked.family] else { return nil }
        if asked.shortest > 0 { alike = Evidence(alike.all.ended(Cells.always).filter { $0.minutes >= asked.shortest }) }
        return UsualAgent(alike, effort: asked.effort, type: asked.type)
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
        func requests(_ usual: UsualAgent?, isEveryModel: Bool) -> Requests? {
            guard let usual, let shape = usual.shape else { return nil }
            return Requests(count: shape.requests, stands: usual.shapeStands!, ended: usual.stands.own, isEveryModel: isEveryModel)
        }
        return requests(usual(Asked(family: session.family, effort: session.effort, type: nil, of: .launch)), isEveryModel: false)
            ?? requests(UsualAgent(Evidence(past.launches.filter { $0.shape != nil }), effort: session.effort, type: nil), isEveryModel: true)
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
