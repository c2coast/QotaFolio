import Foundation

/// An estimate on one account: each line's work as percent of the account's limits, at the prices that a point there has
/// lately had. A line whose model has no price on the account has no figure there, and the rest stands without it.
struct EstimateOnAccount {
    let estimate: Estimate
    let share: ShareOfAccount

    init(_ estimate: Estimate, at prices: PointPrices?) { (self.estimate, share) = (estimate, ShareOfAccount(prices: prices)) }

    /// The places of the lines that have a figure here.
    var figured: [Int] {
        estimate.lines.indices.filter { place in estimate.lines[place].likely.map { share.unpriced($0).isEmpty } ?? false }
    }

    /// The models of a line that have no price here, for a line that has its work.
    func unpriced(_ place: Int) -> [FanOut.Family] { share.unpriced(estimate.lines[place].likely ?? [:]) }

    /// Work as percent of the account's week. Nil for work of a model with no price here.
    func ofWeek(_ work: [FanOut.Family: Double]) -> Double? { share.percent(work, of: .week) }

    /// A line's likely work as percent of the week. Nil for one with no figure here.
    func ofWeek(_ place: Int) -> Double? { estimate.lines[place].likely.flatMap(ofWeek) }

    /// What the whole is likely to take of a limit, with its range. Nil when no line has a figure here, when no work with one
    /// counts there, and for a session's limit whose points have no known measure yet.
    func whole(of limit: Limit.Kind) -> (likely: Double, range: ClosedRange<Double>)? {
        share.whole(figured.map { (estimate.lines[$0].likely!, estimate.lines[$0].spread?.drawn ?? [:]) }, times: estimate.misses, of: limit)
    }

    /// What moves the range most, by percent of the week: a line's swing is what it takes at the highest of each number not
    /// known yet, times the top of the range, less what it takes at the lowest, times the bottom. The largest, and the second
    /// when it is at least half as large.
    var movers: [Int] {
        let range = estimate.learned.ofLayout.ends
        let swings = figured.map { place in
            let spread = estimate.lines[place].spread!
            return (place, swing: (ofWeek(spread.high) ?? 0) * range.upperBound - (ofWeek(spread.low) ?? 0) * range.lowerBound)
        }.sorted { ($1.swing, $0.0) < ($0.swing, $1.0) }
        return swings.prefix(2).filter { $0.swing * 2 >= swings[0].swing }.map(\.0)
    }
}
