import Foundation

/// A point or more of a meter's rise with the work beside it, and the price of a point that such stretches say.
///
/// The meter counts use that leaves no work on this Mac: a chat, another Mac, a session without QotaFolio's plugin. It goes on
/// beside the work, in the same rises, so no single rise says which points are the work's. But it can only make a point look cheap,
/// and it comes and goes, so the prices that it bends are scattered, and those of work alone stand together at the dear end.
///
/// So while the newest five points agree, they are the price. When they do not, it is that of the newest five that stand with
/// the dearest. It takes two points to be the dearest, because work that moved no meter makes its stretch look dear, and one
/// such stretch is no price. A change of plan or of counting that makes a point cheaper is so followed after five points of
/// work, or more when they scatter, and one that makes it dearer after two. Nothing older than thirty points is read, so no
/// old price stays for good.
///
/// It cannot know use that goes on beside all of the work at one pace. That reads as a cheaper plan.
struct Stretch {
    var amount = 0.0, points = 0.0

    var price: Double { amount / points }

    /// The points a stretch holds at least. In less, the meter's steps of a tenth scatter the prices.
    static let size = 1.0
    /// How many times the cheapest the dearest may be where stretches agree.
    static let agreement = 1.5
    /// How many points back the dearest is looked for.
    static let furthest = 30.0

    /// What a point of work takes, or nil when under two points are held or no two agree. A piece whose `amount` is nil is
    /// left out, with its points.
    static func price(
        _ pieces: [ClosedRange<Int>], amount: (ClosedRange<Int>) -> Double?, points: (ClosedRange<Int>) -> Double
    ) -> Double? {
        let all = newestFirst(pieces, amount: amount, points: points)
        func price(_ stretches: [Stretch]) -> Double? {
            let whole = stretches.reduce(into: Stretch()) { $0.take($1) }
            return whole.amount >= Meters.leastAmount ? whole.price : nil
        }
        let newest = upTo(Meters.pointsBack, of: all)
        let prices = newest.map(\.price)
        // One stretch alone, however long, agrees with nothing.
        if newest.count > 1, holds(newest, Meters.pointsBack), prices.min()! > 0, prices.max()! <= prices.min()! * agreement {
            return price(newest)
        }
        for dearest in all.map(\.price).sorted(by: >) where dearest > 0 {
            let alike = upTo(Meters.pointsBack, of: all.filter { $0.price <= dearest && $0.price >= dearest / agreement })
            if holds(alike, Meters.fewestPoints) { return price(alike) }
        }
        return nil
    }

    /// The newest pieces gathered into stretches, back until they hold thirty points. The oldest takes what is left over under a point.
    private static func newestFirst(
        _ pieces: [ClosedRange<Int>], amount: (ClosedRange<Int>) -> Double?, points: (ClosedRange<Int>) -> Double
    ) -> [Stretch] {
        var stretches: [Stretch] = [], open = Stretch()
        for piece in pieces.reversed() where !holds(stretches, furthest) {
            guard let amount = amount(piece) else { continue }
            open.take(Stretch(amount: amount, points: points(piece)))
            if Meters.holds(open.points, size) {
                stretches.append(open)
                open = Stretch()
            }
        }
        if !stretches.isEmpty { stretches[stretches.count - 1].take(open) }
        return stretches
    }

    /// The first of them, until they hold so many points.
    private static func upTo(_ points: Double, of stretches: [Stretch]) -> [Stretch] {
        var some: [Stretch] = []
        for stretch in stretches where !holds(some, points) { some.append(stretch) }
        return some
    }

    private static func holds(_ stretches: [Stretch], _ points: Double) -> Bool {
        Meters.holds(stretches.reduce(0) { $0 + $1.points }, points)
    }

    private mutating func take(_ part: Stretch) {
        amount += part.amount
        points += part.points
    }
}
