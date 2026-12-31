import Foundation

/// How far this person's past bodies of work fell from what the engine would have said of them. A body's miss is what its
/// agents took over what the rung `kind` says of them from only the agents that had ended before its first one started. A
/// body with an agent that the rung could not size then has none.
struct PastMisses: Sendable {
    /// How many agents a body or a layout has. Small bodies are mostly short lookups and miss by more, so each kind has a
    /// range of its own.
    enum Size: Sendable {
        case few, several

        /// Nil for a layout with no agents. The middle of a count that is not known yet may be no whole number.
        init?(agents: Double) {
            guard agents > 0 else { return nil }
            self = agents < 3 ? .few : .several
        }
    }

    private struct Miss: Sendable {
        let startedAt: Date, endedAt: Date
        /// The power of two that the miss is.
        let power: Double
    }

    /// By their end.
    private let misses: [Size: [Miss]]

    /// The most bodies of a size that are learned from, the latest by their end.
    static let most = 100

    /// `bodies`: by their end. `since`: the start of the record as it was, for a question that is asked as of a past moment.
    init(_ bodies: some Sequence<PastBody>, _ ladder: Ladder, since: Date = .distantPast) {
        misses = Dictionary(grouping: bodies.lazy.filter { $0.startedAt >= since }, by: { Size(agents: Double($0.agents.count))! }).mapValues { bodies in
            bodies.compactMap { body in
                guard let said = ladder.said(of: body.agents, endedIn: since..<body.startedAt), said > 0, body.took > 0 else { return nil }
                return Miss(startedAt: body.startedAt, endedAt: body.endedAt, power: log2(body.took / said))
            }
        }
    }

    /// The misses that were known at a moment: of the latest bodies of a size that had been quiet for ten minutes.
    private func latest(_ size: Size, at moment: Date) -> ArraySlice<Miss> {
        (misses[size] ?? []).prefix { moment.timeIntervalSince($0.endedAt) >= PastBody.quiet }.suffix(Self.most)
    }

    private func set(_ size: Size, at moment: Date) -> MissSet { MissSet(latest(size, at: moment).map(\.power)) }

    /// What an estimate made at a moment takes from them.
    ///
    /// - `agents`: how many the layout has that a past body would count.
    func learned(for agents: Double, at moment: Date) -> Learned { learned(Size(agents: agents), at: moment) }

    private func learned(_ size: Size?, at moment: Date) -> Learned {
        let level = set(.several, at: moment)
        guard let size else { return Learned(level: level, range: nil) }
        return Learned(level: level, range: (size, size == .several ? level : set(size, at: moment)))
    }

    /// How many of the latest bodies of a size were held by the range that an estimate made when each began would have printed.
    func held(_ size: Size, at moment: Date) -> Int {
        latest(size, at: moment).count { learned(size, at: $0.startedAt).holds($0.power) }
    }
}

/// The misses of the latest bodies of a size, with ten made-up ones beside them. The ten are what a new Mac starts from: half
/// to twice, around level. They fade as the person's own come in, so nothing changes at a threshold.
struct MissSet: Sendable {
    /// Powers of two.
    private static let madeUp = [-1.25, -0.75, -0.5, -0.3, -0.1, 0.1, 0.3, 0.5, 0.75, 1.25]
    /// How many are the person's own.
    let own: Int
    private let powers: [Double]

    static let start = MissSet([])

    init(_ own: [Double]) { (self.own, powers) = (own.count, (own + Self.madeUp).sorted()) }

    /// The miss below which this share of the set lies. Each value is the middle of an equal share, and between two of them runs
    /// a straight line, on the logarithms.
    func miss(at share: Double) -> Double {
        let place = min(max(share * Double(powers.count) - 0.5, 0), Double(powers.count - 1)), below = Int(place)
        return exp2(powers[below] + (place - Double(below)) * (powers[min(below + 1, powers.count - 1)] - powers[below]))
    }
}

/// What an estimate takes from past bodies of work: the level of its likely figure, and its range.
struct Learned: Sendable {
    /// What an agent that has not run yet is multiplied by: the middle miss of the bodies of three agents or more, whatever
    /// the layout's own count. Bodies of one or two were small work, and a plan cut in two is not.
    let level: Double
    /// How many past bodies the level stands on.
    let levelStandsOn: Int
    /// The size of the bodies whose misses set the range, and how many they are. Nil for a layout with no agents that a past
    /// body would hold: nothing on record says how far such work misses.
    let rangeStandsOn: (size: PastMisses.Size, bodies: Int)?
    private let misses: MissSet, over: Double

    /// From how many past bodies on a text says that a figure is learned, and not that it leans on few.
    static let many = 30

    /// The share of misses below the range, and above it: it is made to hold eight in ten.
    static let tenth = 0.1

    /// What a line that says a `size` is multiplied by besides. Whoever judges a piece of work against a usual agent says too
    /// much. The number was measured on one record, by readers who judged past work before they knew what it took. It names
    /// nobody, and the person's own kept estimates are to replace it.
    ///
    /// No text says it: the reader may be the one who writes the next size, and he would allow for it twice.
    static let sizeCorrection = 0.8

    init(level: MissSet, range: (size: PastMisses.Size, set: MissSet)?) {
        (self.level, levelStandsOn) = (level.miss(at: 0.5), level.own)
        rangeStandsOn = range.map { ($0.size, $0.set.own) }
        misses = range?.set ?? .start
        over = range == nil ? 1 : self.level
    }

    /// How many times the likely figure such work takes at this share of its misses: at most 1 below the middle, and at least 1
    /// from there on. The misses and the level can come from bodies of two sizes. Small bodies that were nearly all cheap would
    /// else put the likely figure above the top of its own range, and a text would say that work fits which likely does not.
    func times(at share: Double) -> Double {
        let times = misses.miss(at: share) / over
        return share < 0.5 ? min(times, 1) : max(times, 1)
    }

    /// The two ends of the range, in times the likely figure.
    var range: ClosedRange<Double> { times(at: Self.tenth)...times(at: 1 - Self.tenth) }

    /// Whether the range holds a past body, by the power of two that its miss is. A miss is over what was said before the level,
    /// and the range is around the likely figure, which has the level in it. Two sums of the same work differ in their last digits.
    func holds(_ power: Double) -> Bool {
        let times = power - log2(level)
        return times >= log2(range.lowerBound) - 1e-9 && times <= log2(range.upperBound) + 1e-9
    }
}
