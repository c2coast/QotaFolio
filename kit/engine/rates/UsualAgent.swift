import Foundation

/// This person's usual agent of a model and an effort: the mean of the latest that ended, whatever work they were given.
/// The mean, and not the middle one, because a launch takes the sum of its agents and a few dear ones carry much of it.
struct UsualAgent: Sendable {
    /// What it takes, in the engine's unit of work.
    let units: Double
    /// Its requests, the context it starts with and how far that grows. Nil when fewer than five say it.
    let shape: (requests: Double, first: Double, growth: Double)?
    let stands: Stands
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
    ///
    /// - `alike`: past work of the model, in the order it ended.
    init?(_ alike: [PastWork], effort: FanOut.Effort, type: String?, units: (PastWork) -> Double = \.units) {
        guard let size = Self.mean(alike, effort, type, step: Self.effortStep, units) else { return nil }
        (self.units, stands) = size
        let shaped = alike.filter { $0.shape != nil }
        func mean(_ value: (PastWork.Shape) -> Double) -> Double? { Self.mean(shaped, effort, type, step: 1) { value($0.shape!) }?.mean }
        shape = mean(\.requests).flatMap { requests in mean(\.first).flatMap { first in mean(\.growth).map { (requests, first, $0) } } }
        let own = alike.filter { $0.effort == effort }.suffix(Self.most)
        minutes = own.map(\.minutes).middle
        func isTheirs(_ saying: Int) -> Bool { saying >= Self.enough || saying == own.count }
        isShapeTheirs = isTheirs(own.count { $0.shape != nil })
        let briefs = own.compactMap { $0.shape?.briefChars.map(Double.init) }
        briefChars = isTheirs(briefs.count) ? briefs.middle : nil
    }

    /// The mean at an effort, and of a type at it. Ten agents at the effort stand alone. Fewer lean on the nearest effort
    /// that has ten, moved by `step` for each effort between, as ten more agents would weigh. A type leans the same way on
    /// all agents at the effort.
    private static func mean(
        _ alike: [PastWork], _ effort: FanOut.Effort, _ type: String?, step: Double, _ value: (PastWork) -> Double
    ) -> (mean: Double, stands: Stands)? {
        guard alike.count >= Ladder.fewest else { return nil }
        func sum(_ some: ArraySlice<PastWork>) -> Double { some.reduce(0) { $0 + value($1) } }
        func leaning(_ some: ArraySlice<PastWork>, on beside: Double) -> Double {
            (sum(some) + Double(enough) * beside) / Double(some.count + enough)
        }
        let efforts = FanOut.Effort.allCases, place = efforts.firstIndex(of: effort)!
        let at = efforts.map { effort in alike.filter { $0.effort == effort }.suffix(most) }
        let own = at[place]

        var size: Double, lean: Stands.Lean?
        if own.count >= enough {
            size = sum(own) / Double(own.count)
        } else if let near = efforts.indices.filter({ at[$0].count >= enough }).min(by: { (abs($0 - place), $0) < (abs($1 - place), $1) }) {
            size = leaning(own, on: sum(at[near]) / Double(at[near].count) * pow(step, Double(place - near)))
            lean = .effort(efforts[near], count: at[near].count, steps: abs(place - near))
        } else {
            let all = alike.suffix(most)
            size = leaning(own, on: sum(all) / Double(all.count))
            lean = .everyEffort(count: all.count)
        }
        guard let type else { return (size, Stands(own: own.count, leansOn: lean, ofType: nil)) }
        let ofType = alike.filter { $0.effort == effort && $0.type == type }.suffix(most)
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
