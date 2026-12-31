import Foundation

/// How far this person's past bodies of work fell from what the engine would have said of them. A body's miss is what its
/// agents took over what the usual agents say of them from only the agents that had ended before its first one started. A
/// body with an agent that nothing could size then has none, and one of one or two agents is left out: those were short lookups,
/// which nobody lays out.
struct PastMisses: Sendable {
    private struct Miss: Sendable {
        let endedAt: Date
        /// The power of two that the miss is.
        let power: Double
    }

    /// By their end.
    private let misses: [Miss]

    /// The most bodies, and the most ended estimates, that are learned from, the latest by their end. The fewest agents of such a body.
    static let most = 100, fewestAgents = 3

    /// `bodies`: by their end. `since`: the start of the record as it was, for a question that is asked as of a past moment.
    init(_ bodies: some Sequence<PastBody>, _ ladder: Ladder, since: Date = .distantPast) {
        misses = bodies.compactMap { body in
            guard body.agents.count >= Self.fewestAgents, body.startedAt >= since,
                  let said = ladder.said(of: body.agents, endedIn: since..<body.startedAt), said > 0, body.took > 0 else { return nil }
            return Miss(endedAt: body.endedAt, power: log2(body.took / said))
        }
    }

    /// What an estimate made at a moment takes from the bodies that had been quiet for ten minutes, and from its person's estimates
    /// whose work had ended.
    func learned(with ended: [EndedEstimate], at moment: Date) -> Learned {
        Learned(bodies: misses.prefix { moment.timeIntervalSince($0.endedAt) >= PastBody.quiet }.suffix(Self.most).map(\.power),
                estimates: ended.filter { $0.endedAt <= moment }.sorted { $0.endedAt < $1.endedAt }.suffix(Self.most))
    }
}

/// Misses of the person's own with ten made-up ones beside them. The ten are what a new Mac starts from, and they fade as the
/// person's own come in, so nothing changes at a threshold.
private struct MissSet: Sendable {
    /// Powers of two whose tenth is a half and whose ninetieth is twice.
    private static let madeUp = [-1.25, -0.75, -0.5, -0.3, -0.1, 0.1, 0.3, 0.5, 0.75, 1.25]
    private let powers: [Double]

    /// `start`: where the tenth and the ninetieth of the ten lie. Those below 1 are stretched to the one, and the others to the other.
    init(_ own: [Double], from start: ClosedRange<Double>) {
        powers = (own + Self.madeUp.map { $0 * abs(log2($0 < 0 ? start.lowerBound : start.upperBound)) }).sorted()
    }

    /// The miss below which this share of the set lies.
    func miss(at share: Double) -> Double { powers.times(at: share) }
}

extension [Double] {
    /// Of sorted powers of two, the number below which this share of them lies. Each is the middle of an equal share, and between two of
    /// them runs a straight line.
    func times(at share: Double) -> Double {
        let place = Swift.min(Swift.max(share * Double(count) - 0.5, 0), Double(count - 1)), below = Int(place)
        return exp2(self[below] + (place - Double(below)) * (self[Swift.min(below + 1, count - 1)] - self[below]))
    }
}

/// How far work falls from its likely figure, said in times that figure.
struct Width: Sendable {
    fileprivate let sets: [MissSet]
    /// What the likely figure was multiplied by already.
    fileprivate var over = 1.0

    /// How many times the likely figure such work takes at this share of its misses, by the widest of the sets.
    func times(at share: Double) -> Double {
        let times = sets.map { $0.miss(at: share) / over }
        return share < 0.5 ? times.min()! : times.max()!
    }

    /// The range: eight in ten lie in it.
    var ends: ClosedRange<Double> { times(at: 0.1)...times(at: 0.9) }
}

/// What an estimate takes from the past: the level of its likely figure, and how wide its range is.
///
/// Work misses its estimate for two reasons. A usual agent is no particular agent, and past bodies of work say how far that
/// falls. And a layout leaves out or guesses what the work turns out to need, which no body says, because it is known with the agents
/// that truly ran. Only an estimate that was kept until its work ended does.
struct Learned: Sendable {
    /// What an agent that has not run yet is multiplied by: the middle miss of the bodies.
    let level: Double
    /// How many past bodies stand behind the level and `ofAgents`.
    let bodies: Int
    /// The estimates whose work has ended that `ofLayout` holds, oldest first.
    let estimates: [EndedEstimate]
    /// How far usual agents miss alone, and how far a layout does, which is the range of an estimate.
    let ofAgents: Width, ofLayout: Width

    /// From how many past bodies on a text says that a figure is learned, and not that it leans on few.
    static let many = 30

    /// Where both sets of misses start for agents.
    static let start = 0.5...2.0

    /// How far a layout's own miss is taken to reach, below and above. The two were measured on one record, on works laid out as they
    /// stood before they ran. They name nobody, and the person's own kept estimates are to replace them.
    static let startOfLayout = 0.4...2.8

    /// What a line that says a `size` is multiplied by besides. Whoever judges a piece of work against a usual agent says too
    /// much. The number was measured on one record, by readers who judged past work before they knew what it took. It names
    /// nobody, and the person's own kept estimates are to replace it.
    ///
    /// No text says it: the reader may be the one who writes the next size, and he would allow for it twice.
    static let sizeCorrection = 0.8

    /// - `bodies`: the powers of two that their misses are.
    /// - `estimates`: they can widen the range and not narrow it, because none says what a session's own work took yet, and that is
    ///   said worst. So at every share the start stands beside them.
    fileprivate init(bodies: [Double], estimates: [EndedEstimate]) {
        let set = MissSet(bodies, from: Self.start)
        level = set.miss(at: 0.5)
        (self.bodies, self.estimates) = (bodies.count, estimates)
        ofAgents = Width(sets: [set], over: level)
        // Two misses that have nothing to do with each other come together as the root of their squares, on the logarithms.
        func both(_ one: Double, _ other: Double) -> Double { hypot(log2(one), log2(other)) }
        let agents = ofAgents.ends, layout = Self.startOfLayout
        let start = exp2(-both(agents.lowerBound, layout.lowerBound))...exp2(both(agents.upperBound, layout.upperBound))
        ofLayout = Width(sets: [MissSet(estimates.map { log2($0.took / $0.said) }, from: start), MissSet([], from: start)])
    }
}
