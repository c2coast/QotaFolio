import Foundation

/// What the agents of each line of an estimate came to, beside what was said of them: what is learned from an estimate when
/// its work has ended, and what is to be kept of it. All of it is numbers, and none of it is a word of the layout.
///
/// `cameTo` is what an agent took against the usual agent of that day, by the measure that a `size` is written in. Set beside
/// the size that was written it says how such a judgement runs. An agent written as 4 is counted as 3.2, and when it takes 2.4
/// usual agents its line reads 4, 3.2 and 2.4. So what is learned from it is learned by the size that was written.
public struct EstimateAccount: Sendable, Equatable {
    /// The lines of agents and of messages, in the layout's order.
    public let lines: [Line]
    /// What the whole says to the next estimates. Nil when it teaches nothing: when the loop launched no agent for it, when an agent of it still
    /// runs or it was quiet for less than ten minutes, because that is a part of its work, and when nothing was said of what can be held here.
    public let ended: EndedEstimate?

    public struct Line: Sendable, Equatable {
        /// The line's place in the kept estimate.
        public let place: Int
        /// The size as it was written, and what an agent was counted as for it, both against the usual agent.
        public let size: Double?, countedAs: Double?
        /// The units of the usual agent of that day, and what it was multiplied by for past bodies of work: 1 for a pane and a message.
        public let usual: Double?, level: Double
        /// The units that what an agent carried and read was said to add.
        public let beside: Double?
        /// How many of the line ended with an answer and were heard from their start, and the units that those took together.
        public let ended: Int, took: Double
        /// False when another line fits the same agents, so which agent was of which is known from the order they began alone.
        public let isToldApart: Bool

        /// What one agent came to, in usual agents: what it took less what was beside, over the usual agent at the level. Nil when
        /// none ended, and for a line that no usual agent stood behind.
        public var cameTo: Double? {
            guard ended > 0, let usual, let beside, usual > 0 else { return nil }
            return (took / Double(ended) - beside) / (usual * level)
        }
    }

    private init(_ work: EstimateWork, _ turns: OwnTurns?, at now: Date) {
        ended = Self.ended(work, turns, at: now)
        let alike = Set(work.alike.joined())
        lines = work.kept.lines.enumerated().compactMap { place, line in
            guard let agents = line.agents else { return nil }
            let taught = work.ofLine[place].filter(\.teaches)
            return Line(place: place, size: line.size, countedAs: line.countedAs, usual: line.usual, level: work.kept.level(of: agents), beside: line.beside,
                        ended: taught.count, took: taught.reduce(0) { $0 + $1.units }, isToldApart: !alike.contains(place))
        }
    }

    /// A line that never ran stays in what was said, and what the loop launched past the lines is in what it took: both are the layout's own
    /// miss. In neither are a line with no figure, what the session did itself, and its own turns when they are not known.
    private static func ended(_ work: EstimateWork, _ turns: OwnTurns?, at now: Date) -> EndedEstimate? {
        let launched = (work.ofLine.joined() + work.inNoPart).contains { !$0.isMessage && $0.parent == work.kept.loop }
        guard launched, let since = work.quietSince, now.timeIntervalSince(since) >= PastBody.quiet else { return nil }
        func units(_ work: EstimateReading.Work) -> Double { work.values.reduce(0, +) }
        var said = 0.0, took = units(EstimateWork.took(work.inNoPart))
        for (place, line) in work.kept.lines.enumerated() {
            guard let likely = line.likely, line.who != .ownWork else { continue }
            if line.who == .ownTurns {
                guard let turns else { continue }
                took += units(turns.work)
            } else {
                took += units(EstimateWork.took(work.ofLine[place]))
            }
            said += units(likely)
        }
        return EndedEstimate(endedAt: since, said: said, took: took, ends: work.kept.ends)
    }

    /// What the runs until `now` say of an estimate.
    ///
    /// - `runs` and `rows`: from thirty days before it was made.
    public init(of kept: KeptEstimate, runs: [Run], rows: [AgentRun], at now: Date) {
        let work = EstimateWork(kept, runs: runs, rows: rows, isOver: true, at: now)
        self.init(work, OwnTurns(work, runs), at: now)
    }
}
