import Foundation

/// An estimate on one account: each line's work as percent of the account's limits, at the prices that a point there has
/// lately had. A line whose model has no price on the account has no figure there, and the rest stands without it.
struct EstimateOnAccount {
    let estimate: Estimate
    private let prices: PointPrices?

    init(_ estimate: Estimate, at prices: PointPrices?) { (self.estimate, self.prices) = (estimate, prices) }

    /// The places of the lines that have a figure here.
    var figured: [Int] {
        estimate.lines.indices.filter { place in estimate.lines[place].likely.map { $0.keys.allSatisfy { prices?.price(of: $0) != nil } } ?? false }
    }

    /// The models of a line that have no price here, for a line that has its work.
    func unpriced(_ place: Int) -> [FanOut.Family] {
        let families = estimate.lines[place].likely ?? [:]
        return FanOut.Family.allCases.filter { families[$0] != nil && prices?.price(of: $0) == nil }
    }

    /// Work as percent of the account's week. Nil for work of a model with no price here.
    func ofWeek(_ work: [FanOut.Family: Double]) -> Double? { percent(work, of: .week) }

    /// A line's likely work as percent of the week. Nil for one with no figure here.
    func ofWeek(_ place: Int) -> Double? { estimate.lines[place].likely.flatMap(ofWeek) }

    /// What the whole is likely to take of a limit, with its range. Nil when no line has a figure here, when no work with one
    /// counts there, and for a session's limit whose points have no known measure yet.
    func whole(of limit: Limit.Kind) -> (likely: Double, range: ClosedRange<Double>)? {
        let figured = figured
        var one: [FanOut.Family: Double] = [:]
        for family in Set(figured.flatMap { estimate.lines[$0].likely!.keys }) { one[family] = self.percent([family: 1], of: limit) }
        guard !one.isEmpty else { return nil }
        func percent(_ work: [FanOut.Family: Double]) -> Double { work.reduce(0) { $0 + $1.value * (one[$1.key] ?? 0) } }

        let lines = figured.map { estimate.lines[$0] }
        var draws = Array(repeating: 0.0, count: Draws.count), fixed = 0.0
        for line in lines {
            guard let drawn = line.spread?.drawn, !drawn.isEmpty else { fixed += percent(line.likely!); continue }
            for (family, units) in drawn {
                guard let one = one[family] else { continue }
                for draw in units.indices { draws[draw] += units[draw] * one }
            }
        }
        for draw in draws.indices { draws[draw] = (draws[draw] + fixed) * estimate.misses[draw] }
        return (lines.reduce(0) { $0 + percent($1.likely!) }, Draws.range(draws))
    }

    /// What moves the range most, by percent of the week: a line's swing is what it takes at the highest of each number not
    /// known yet, times the top of the range, less what it takes at the lowest, times the bottom. The largest, and the second
    /// when it is at least half as large.
    var movers: [Int] {
        let range = estimate.learned.range
        let swings = figured.map { place in
            let spread = estimate.lines[place].spread!
            return (place, swing: (ofWeek(spread.high) ?? 0) * range.upperBound - (ofWeek(spread.low) ?? 0) * range.lowerBound)
        }.sorted { ($1.swing, $0.0) < ($0.swing, $1.0) }
        return swings.prefix(2).filter { $0.swing * 2 >= swings[0].swing }.map(\.0)
    }

    private func percent(_ work: [FanOut.Family: Double], of limit: Limit.Kind) -> Double? {
        guard let prices else { return nil }
        return PointsTaken(by: work.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key, $0.value) }, at: prices)?.percent(of: limit)
    }
}
