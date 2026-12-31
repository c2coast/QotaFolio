import Foundation

/// The draws a range is read from. Each has one miss for the whole work, from a half to twice for eight in ten, and a count
/// for every number not known yet. They are evenly spaced quantiles in an order that a fixed generator gives, so one layout
/// is priced the same twice, and another can be priced on the same draws.
///
/// The width is fixed: a half to twice held about three launches in four on one record. It is not learned yet, and the text
/// says so.
enum Draws {
    static let count = 2000
    static let halfToTwice = 2.0

    /// How many times the likely figure each draw takes.
    static let misses: [Double] = {
        let tenth = normal(0.9)
        return shuffled(quantiles.map { pow(halfToTwice, normal($0) / tenth) }, seed: 0x71_6f_74_61)
    }()

    /// A count of a line for each draw, evenly over the whole numbers of its range.
    static func counts(from low: Int, to high: Int, of line: LineID) -> [Double] {
        let width = Double(high - low + 1)
        return shuffled(quantiles.map { Double(low) + ($0 * width).rounded(.down) }, seed: seed(line))
    }

    /// The 10th and the 90th percentile of an amount said for each draw.
    static func range(_ amounts: [Double]) -> ClosedRange<Double> {
        let sorted = amounts.sorted(), tenth = amounts.count / 10
        func between(_ i: Int) -> Double { (sorted[i - 1] + sorted[i]) / 2 }
        return between(tenth)...between(amounts.count - tenth)
    }

    private static let quantiles = (0..<count).map { (Double($0) + 0.5) / Double(count) }

    /// The point of the normal curve below which this share of it lies, found by halving.
    private static func normal(_ share: Double) -> Double {
        var low = -10.0, high = 10.0
        for _ in 0..<60 {
            let middle = (low + high) / 2
            if erfc(-middle / 2.0.squareRoot()) / 2 < share { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    private static func seed(_ line: LineID) -> UInt64 {
        // `Hasher` is seeded anew in every process. This is the same everywhere.
        let id = if case .layout(let id) = line { id } else { line.said }
        return id.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }

    private static func shuffled(_ values: [Double], seed: UInt64) -> [Double] {
        var fixed = Fixed(state: seed)
        return values.shuffled(using: &fixed)
    }

    /// A counter whose every step is mixed until its bits are even.
    private struct Fixed: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9e37_79b9_7f4a_7c15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xbf58_476d_1ce4_e5b9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94d0_49bb_1331_11eb
            return mixed ^ (mixed >> 31)
        }
    }
}
