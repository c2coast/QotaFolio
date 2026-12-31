import Foundation

/// An estimate as it is kept while its work runs and after: what was said of each line, in numbers and in Claude Code's own
/// words. `EstimateWork` finds the runs that are its work, and a reading and an account hold it against them.
///
/// It has none of the layout's own words, because a layout is about somebody's work: no id, no path, no name, and nothing of
/// what a line does or why its size was said. An agent's type is a free text there too, so one is kept only when a run on
/// record has it. A line is called by its place, and by who works in it.
public struct KeptEstimate: Sendable, Equatable {
    /// When it was made.
    public let at: Date
    /// The id of the loop that asked: a conversation, or a pane's agent. What that loop launches from then on is its work.
    public let loop: String
    /// What past bodies of work had set for agents that had not run yet.
    public let level: Double
    /// The two ends of the whole's range, each in times its likely figure.
    public let ends: ClosedRange<Double>
    /// In the layout's order, those that the program added last.
    public let lines: [Line]

    /// Work is in the engine's unit, by the family of the model that does it.
    public struct Line: Sendable, Equatable {
        public let who: Who
        /// As it was written: what one agent takes against the usual one, by whoever laid out the work.
        public let size: Double?
        /// How many usual agents one was counted as, before the level: `Learned.sizeCorrection` of the size, or the briefs for each.
        /// Nil for a line that stands on no usual agent, as the next two.
        public let countedAs: Double?
        /// The units of the usual agent of that day.
        public let usual: Double?
        /// The units that what it carries and reads added to one agent.
        public let beside: Double?
        /// What one agent, and the whole line, were likely to take. Nil when nothing sized it.
        public let one: [FanOut.Family: Double]?, likely: [FanOut.Family: Double]?
        /// How many requests the session was said to make while agents run, for its own turns.
        public let requests: Double?

        public var agents: Agents? { if case .agents(let agents) = who { agents } else { nil } }
    }

    public enum Who: Sendable, Equatable {
        case agents(Agents)
        /// Work that the session does itself.
        case ownWork
        /// What launching agents and reading their reports takes the session.
        case ownTurns
        /// What agents are asked after their first report.
        case askedLater
    }

    public struct Agents: Sendable, Equatable {
        /// Nil when the layout left them to a session that was not known.
        public let family: FanOut.Family?, effort: FanOut.Effort?
        /// Nil when the layout named none, or one that no run on record has.
        public let type: String?
        public let kind: Takeoff.Kind
        public let lowest: Int, highest: Int
        /// Whether the number was counted or said by whoever plans the work, and not assumed or left open.
        public let isKnown: Bool
        /// The places of the line whose agents launch these, and of the one that these messages go back to.
        public let to: Int?, again: Int?
    }

    /// - `runs`: those that the estimate was made from, which say the types there are.
    public init(_ estimate: Estimate, loop: String, runs: [Run]) {
        (at, self.loop, level, ends) = (estimate.at, loop, estimate.learned.level, estimate.ends)
        let types = Set(runs.compactMap(\.type)), layout = estimate.takeoff.lines
        lines = zip(layout, estimate.lines).map { line, sized in
            func place(_ id: LineID?) -> Int? { id.flatMap { id in layout.firstIndex { $0.id == id } } }
            let who: Who = switch line.work {
            case .agents(let agents):
                .agents(Agents(
                    family: agents.model ?? estimate.session?.family, effort: agents.effort ?? estimate.session?.effort, type: agents.type.flatMap { types.contains($0) ? $0 : nil },
                    kind: agents.kind, lowest: agents.count.lowest, highest: agents.count.highest, isKnown: agents.count.isKnown,
                    to: place(agents.to), again: place(agents.again)))
            case .session: .ownWork
            case .added: line.id == .handling ? .ownTurns : .askedLater
            }
            let (usual, beside, times, requests): (Double?, Double?, Double?, Double?) = switch sized.basis {
            case .agents(let basis): (basis.usual.units, basis.beside, basis.times, nil)
            case .session(let basis): (basis.usual.units, basis.given.beside, basis.size.times, nil)
            case .handling(let basis): (nil, nil, nil, basis.requests)
            case .later, .none: (nil, nil, nil, nil)
            }
            return Line(who: who, size: line.size, countedAs: times.map { $0 * (line.size == nil ? 1 : Learned.sizeCorrection) },
                        usual: usual, beside: beside, one: sized.one, likely: sized.likely, requests: requests)
        }
    }
}

extension KeptEstimate {
    /// Whether the later work of a line's agents is in the line for what agents are asked later: `Takeoff.isAskedLater`, by places.
    func isAskedLater(_ place: Int) -> Bool {
        guard let agents = lines[place].agents, agents.kind == .subagent, agents.again == nil else { return false }
        return !lines.contains { $0.agents?.again == place }
    }

    /// The place of one of the two added lines.
    func place(of who: Who) -> Int? { lines.firstIndex { $0.who == who } }

    /// What an agent of a line was multiplied by. The level is on no pane and on no message.
    func level(of agents: Agents) -> Double { agents.again == nil && agents.kind != .pane ? level : 1 }
}

private extension Estimate {
    /// The ends of the whole's range over its likely figure, on the units of every line that has some.
    var ends: ClosedRange<Double> {
        let figured = lines.filter { $0.likely != nil }
        func sum(_ work: [FanOut.Family: Double]) -> Double { work.values.reduce(0, +) }
        let likely = figured.reduce(0) { $0 + sum($1.likely!) }
        guard likely > 0 else { return learned.range }
        var draws = Array(repeating: 0.0, count: Draws.count)
        for line in figured {
            guard let drawn = line.spread?.drawn, !drawn.isEmpty else {
                for draw in draws.indices { draws[draw] += sum(line.likely!) }
                continue
            }
            for units in drawn.values { for draw in draws.indices { draws[draw] += units[draw] } }
        }
        return Draws.range(zip(draws, misses).map { $0 * $1 / likely })
    }
}
