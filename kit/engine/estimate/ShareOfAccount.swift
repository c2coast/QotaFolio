import Foundation

/// Work as percent of one account's limits, at the prices that a point there has lately had. What was said of work and what it
/// took are both turned into percent here, so a change of price never reads as a miss.
struct ShareOfAccount {
    let prices: PointPrices?

    /// The models of some work that have no price here.
    func unpriced(_ work: [FanOut.Family: Double]) -> [FanOut.Family] { FanOut.Family.allCases.filter { work[$0] != nil && prices?.price(of: $0) == nil } }

    /// Nil when a model of the work has no price here, when none of it counts in the limit, and for a session's limit whose points
    /// have no known measure yet.
    func percent(_ work: [FanOut.Family: Double], of limit: Limit.Kind) -> Double? {
        guard let prices else { return nil }
        return PointsTaken(by: work.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key, $0.value) }, at: prices)?.percent(of: limit)
    }

    /// What lines of work together are likely to take of a limit, with the range of it over the draws. A line whose work moves with
    /// a number not known yet has it for each draw. Every line has its prices here.
    ///
    /// - `misses`: how many times the likely figure each draw takes.
    func whole(
        _ lines: [(likely: [FanOut.Family: Double], drawn: [FanOut.Family: [Double]])], times misses: [Double], of limit: Limit.Kind
    ) -> (likely: Double, range: ClosedRange<Double>)? {
        var one: [FanOut.Family: Double] = [:]
        for family in Set(lines.flatMap(\.likely.keys)) { one[family] = self.percent([family: 1], of: limit) }
        guard !one.isEmpty else { return nil }
        func percent(_ work: [FanOut.Family: Double]) -> Double { work.reduce(0) { $0 + $1.value * (one[$1.key] ?? 0) } }

        var draws = Array(repeating: 0.0, count: Draws.count), fixed = 0.0
        for line in lines {
            guard !line.drawn.isEmpty else { fixed += percent(line.likely); continue }
            for (family, units) in line.drawn {
                guard let one = one[family] else { continue }
                for draw in units.indices { draws[draw] += units[draw] * one }
            }
        }
        for draw in draws.indices { draws[draw] = (draws[draw] + fixed) * misses[draw] }
        return (lines.reduce(0) { $0 + percent($1.likely) }, Draws.range(draws))
    }
}
