import Foundation

/// What an amount of work takes of one account's limits, at the prices that a point there has lately had. It is the one
/// place that turns work into percent, for a launch of agents and for work that is no launch.
///
/// The dollars of a model's work, over the account's price of that model, are points of the week. They count in the
/// model's own week too, where a point is `modelShareOfWeek` of the week's. The session's limit takes the week's points
/// times the points of the session that go with one of the week.
struct PointsTaken {
    /// The points of the week that each amount takes, in the order the work was given.
    let points: [Double]
    private let families: [FanOut.Family]
    private let session: Double?

    /// `work` is dollars by model, and a model can be there more than once. None when the account lacks a price for any
    /// model of it: the rest alone would say too little, and another account's price says nothing of this one, whose
    /// plan may be many times larger or smaller.
    init?(by work: [(family: FanOut.Family, dollars: Double)], at prices: PointPrices) {
        points = work.compactMap { work in prices.price(of: work.family).map { work.dollars / $0 } }
        guard points.count == work.count else { return nil }
        families = work.map(\.family)
        session = prices.session
    }

    /// The percent of a limit. None for a model's week when no work counts there, and for a session whose points have no
    /// known measure yet.
    func percent(of limit: Limit.Kind) -> Double? {
        if limit == .session { return session.map { $0 * points.reduce(0, +) } }
        guard limit.isModelWeek else { return points.reduce(0, +) }
        let counted = zip(families, points).filter { $0.0.isCounted(by: limit) }
        return counted.isEmpty ? nil : counted.reduce(0) { $0 + $1.1 } / modelShareOfWeek
    }
}

extension FanOut.Family {
    /// Whether the limit is this model's own week.
    func isCounted(by limit: Limit.Kind) -> Bool {
        limit.isModelWeek && limit.name?.lowercased() == rawValue
    }
}
