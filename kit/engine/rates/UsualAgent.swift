import Foundation

/// This person's usual agent of a model and an effort: the mean of the latest that ended, whatever work they were given.
/// The mean, and not the middle one, because a launch takes the sum of its agents and a few dear ones carry much of it.
struct UsualAgent: Sendable {
    /// What it takes, in the engine's unit of work.
    let units: Double
    /// Its requests, and how far its context grows. Nil when fewer than five say it.
    let shape: (requests: Double, growth: Double)?
    let stands: Stands
    /// What `shape` stands on, which are those alone that say it.
    let shapeStands: Stands?
    /// Whether `shape` can be said of the agents at the effort, and does not come from others: ten of them say theirs, or all do.
    let isShapeTheirs: Bool
    /// The middle of those at the effort: how long they ran, and the length of their briefs, by the same measure as
    /// `isShapeTheirs`. Nil when none says it.
    let minutes: Double?, briefChars: Double?

    /// What a usual agent stands on.
    struct Stands: Sendable {
        /// How many ended at the effort, the latest fifty at most.
        let own: Int
        /// What it leans on when fewer than ten did.
        let leansOn: Lean?
        /// How many of the type that the line names ended at the effort, and whether all of them are among `own`.
        let ofType: (count: Int, isAmongOwn: Bool)?

        enum Lean: Sendable, Equatable {
            /// The nearest effort that has ten, how many it has, and how many efforts away it is.
            case effort(FanOut.Effort, count: Int, steps: Int)
            /// The model at every effort, when no effort has ten.
            case everyEffort(count: Int)
        }
    }

    /// The most agents a mean is over, the latest by their end, and the fewest that need nothing beside them.
    static let most = 50, enough = 10
    /// What one step of effort multiplies an agent by, for an effort with few agents on record. Measured on one record.
    static let effortStep = 1.8

    /// Nil when fewer than five of these are on record.
    init?(_ past: Evidence, effort: FanOut.Effort, type: String?, units: (PastWork) -> Double = \.units) {
        guard let size = Self.mean(past.all, effort, type, step: Self.effortStep, units) else { return nil }
        (self.units, stands) = size
        func mean(_ value: (PastWork.Shape) -> Double) -> (mean: Double, stands: Stands)? { Self.mean(past.shaped, effort, type, step: 1) { value($0.shape!) } }
        let requests = mean(\.requests)
        shape = requests.flatMap { requests in mean(\.growth).map { (requests.mean, $0.mean) } }
        shapeStands = requests?.stands
        let own = past.all.ended(at: effort, Cells.always).suffix(Self.most)
        minutes = own.map(\.minutes).middle
        func isTheirs(_ saying: Int) -> Bool { saying >= Self.enough || saying == own.count }
        isShapeTheirs = isTheirs(own.count { $0.shape != nil })
        let briefs = own.compactMap { $0.shape?.briefChars.map(Double.init) }
        briefChars = isTheirs(briefs.count) ? briefs.middle : nil
    }

    /// What one agent like this past one would have been said to take, from only those that ended within `time`: `units`, as of
    /// a moment. Nil when they were fewer than five.
    static func units(like work: PastWork, in cells: Cells, ended time: Range<Date>) -> Double? {
        mean(cells, work.effort, work.type, step: effortStep, ended: time, \.units)?.mean
    }

    /// The mean at an effort, and of a type at it. Ten agents at the effort stand alone. Fewer lean on the nearest effort
    /// that has ten, moved by `step` for each effort between, as ten more agents would weigh. A type leans the same way on
    /// all agents at the effort. Past agents whose effort is not on record are a cell of their own, which is near to none.
    private static func mean(
        _ cells: Cells, _ effort: FanOut.Effort?, _ type: String?, step: Double, ended time: Range<Date> = Cells.always, _ value: (PastWork) -> Double
    ) -> (mean: Double, stands: Stands)? {
        let all = cells.ended(time)
        guard all.count >= Ladder.fewest else { return nil }
        func sum(_ some: ArraySlice<PastWork>) -> Double { some.reduce(0) { $0 + value($1) } }
        func leaning(_ some: ArraySlice<PastWork>, on beside: Double) -> Double {
            (sum(some) + Double(enough) * beside) / Double(some.count + enough)
        }
        let own = cells.ended(at: effort, time).suffix(most)

        /// The nearest effort that has ten, and how many steps up from it this one is.
        func nearest() -> (effort: FanOut.Effort, agents: ArraySlice<PastWork>, up: Int)? {
            let efforts = FanOut.Effort.allCases
            guard let place = effort.flatMap(efforts.firstIndex) else { return nil }
            return efforts.indices.map { (efforts[$0], cells.ended(at: efforts[$0], time).suffix(most), place - $0) }
                .filter { $0.1.count >= enough }.min { (abs($0.2), -$0.2) < (abs($1.2), -$1.2) }
        }

        var size: Double, lean: Stands.Lean?
        if own.count >= enough {
            size = sum(own) / Double(own.count)
        } else if let near = nearest() {
            size = leaning(own, on: sum(near.agents) / Double(near.agents.count) * pow(step, Double(near.up)))
            lean = .effort(near.effort, count: near.agents.count, steps: abs(near.up))
        } else {
            let latest = all.suffix(most)
            size = leaning(own, on: sum(latest) / Double(latest.count))
            lean = .everyEffort(count: latest.count)
        }
        guard let type else { return (size, Stands(own: own.count, leansOn: lean, ofType: nil)) }
        let ofType = cells.ended(of: type, at: effort, time).suffix(most)
        size = leaning(ofType, on: size)
        return (size, Stands(own: own.count, leansOn: lean, ofType: (ofType.count, own.count { $0.type == type } == ofType.count)))
    }
}

extension Collection<Double> {
    /// The middle value, or half-way between the middle two. Nil when there is none.
    var middle: Double? {
        let sorted = sorted()
        return sorted.isEmpty ? nil : (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }
}
