import Foundation

/// The stretches of an account's readings that a price is taken over, and the price.
///
/// A meter moves in steps, of a tenth of a percent or of a whole one. So a rise carries the work since the rise before it,
/// and work since the last rise shows in no rise yet. A stretch that began or ended between two rises would count work
/// without its points, or points without their work. A piece therefore runs from one rise of a meter to the next.
extension Meters {
    /// How many points of the week a price goes back over, and the fewest it stands on.
    static let pointsBack = 5.0, fewestPoints = 2.0
    /// The least that pieces hold when they hold anything, a cent or a hundredth of a point. Sums that cancel leave less.
    static let leastAmount = 0.01

    /// The pieces of a meter in time order, each from the poll it starts after to the poll of its rise.
    ///
    /// A piece also starts at the first poll of a week, where the meter stands at zero, when the poll before it is no
    /// more than an hour older. Two things break the walk, and the next rise only starts it again. After more than an
    /// hour with no poll the app was off, and saw no spend. At 100 percent work goes on with no rise to show for it.
    /// A fall is no rise: a banked reset gives points back, and undoes no work.
    func pieces(of meter: Meter) -> [ClosedRange<Int>] {
        let used = used(meter)
        var pieces: [ClosedRange<Int>] = []
        var start: Int?
        for i in t.indices.dropFirst() {
            if t[i] - t[i - 1] > secondsPerHour || pinned(meter, i) {
                start = nil
            } else if resets[i] != resets[i - 1] {
                start = i
            } else if used[i] > used[i - 1] {
                if let start { pieces.append(start...i) }
                start = i
            }
        }
        return pieces
    }

    /// The points a meter rose over a piece.
    func rise(of meter: Meter, over piece: ClosedRange<Int>) -> Double {
        let used = used(meter)
        return zip(piece, piece.dropFirst()).reduce(0) { $0 + max(0, used[$1.1] - used[$1.0]) }
    }

    /// For each poll, whether credits paid for work since the poll before it. Such work has dollars and moves no meter.
    ///
    /// A poll that says no credits changes nothing. When the next that says them says another amount, the work was anywhere between
    /// the two that did, so every poll between counts as paid. The amount starts at zero each month, so a fall to zero is no use.
    var paidByCredits: [Bool] {
        var paid = readings.map { _ in false }
        var last: (poll: Int, used: Double)?
        for (poll, reading) in readings.enumerated() {
            guard let used = reading.creditsUsed else { continue }
            if let last, used > 0, used != last.used { for between in last.poll + 1...poll { paid[between] = true } }
            last = (poll, used)
        }
        return paid
    }

    /// Whether so many points are held. Ten tenths do not add up to 1 in a `Double`, so a thousandth less counts as held.
    static func holds(_ points: Double, _ least: Double) -> Bool { points >= least - 0.001 }

    /// What one point has lately taken: the amount over the points of the newest pieces, back until they hold five
    /// points. None under two points, and none when the pieces hold no amount. It is for an amount that the provider counts
    /// with the points, as the session's is. What work takes is `Stretch.price`.
    static func perPoint(
        _ pieces: [ClosedRange<Int>], amount: (ClosedRange<Int>) -> Double, points: (ClosedRange<Int>) -> Double
    ) -> Double? {
        var held = (amount: 0.0, points: 0.0)
        for piece in pieces.reversed() where !holds(held.points, pointsBack) {
            held.amount += amount(piece)
            held.points += points(piece)
        }
        return holds(held.points, fewestPoints) && held.amount >= leastAmount ? held.amount / held.points : nil
    }
}
