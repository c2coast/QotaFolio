import Foundation

/// The work that an account's prices stand on: every stretch of its record since the newest step, and the price that comes
/// out of them. The account has two, one over the meter of the model with a limit of its own and one over the rest of
/// its week.
///
/// A step is a change in what the provider counts for the same work, such as the end of a holiday that counts it at half. The
/// prices of before it are then wrong by as much, so the window starts again at it. No calendar says when: the work
/// itself does, once two stretches in a row took much more, or much less, than the window before them says. One alone does not,
/// because work that the record cannot see, such as chat, moves the meter too, in bursts. For the same reason a stretch
/// that holds no work is left out, and two that took far more than any change of plan explains start nothing again.
///
/// Until the account's own work can teach both prices, a dollar of Sonnet counts as 1.4 of Opus. On two accounts of
/// one person's record it counted 1.35 (1.29 to 1.44) on the 5.5 models and 1.47 (1.33 to 1.57) on the 5.6 models, and a
/// figure met outside, 1.37, agrees.
struct PriceWindow {
    /// The model that a dollar was spent on, as far as the price goes: Sonnet, or any other that the meter counts.
    enum Column { case main, sonnet }

    /// A part of the record between two rises of the meter: when it starts, in seconds since 1970, the points of the week
    /// that it took, and the dollars spent in it.
    struct Stretch {
        var start: Double
        var points = 0.0
        var main = 0.0, sonnet = 0.0

        var dollars: Double { main + sonnet }
    }

    /// The dollars for one point.
    enum Price {
        /// Each column has its own.
        case apart(main: Double, sonnet: Double)
        /// The record cannot tell the two apart, so Sonnet's is the main column's over `sonnetWeight`. The column with the
        /// fewer dollars behind it is the one whose price is assumed.
        case assumed(main: Double, fewer: Column)

        func dollars(_ column: Column) -> Double {
            switch (self, column) {
            case (.apart(let main, _), .main), (.assumed(let main, _), .main): main
            case (.apart(_, let sonnet), .sonnet): sonnet
            case (.assumed(let main, _), .sonnet): main / sonnetWeight
            }
        }
    }

    /// None under two points.
    let price: Price?
    /// The points that the window holds.
    let points: Double
    /// When the window started again, in seconds since 1970. None when the record holds no step.
    let step: Double?

    /// How far a stretch must be from what the window says for it to depart: a change of counting is a step of one and a
    /// half times or more, and a stretch is seldom off by a fifth.
    static let departure = 1.4

    /// How many times what the window says a stretch may take and still be a sign of a step. The widest change between
    /// Claude's plans is ten times, and chat with a few cents of work beside it takes hundreds of times what they say.
    static let widestStep = 12.0

    /// The dollars of Opus that a dollar of Sonnet counts as, until the account's own work says.
    static let sonnetWeight = 1.4

    /// `pieces`: the parts of the record from one rise of the meter to the next, oldest first.
    init(_ pieces: [Stretch]) {
        let stretches = Self.stretches(pieces)
        var first = 0
        for newest in stretches.indices.dropFirst(2) {
            guard let before = Price(stretches[first..<newest - 1]) else { continue }
            if Self.isStep(stretches[newest - 1...newest], from: before) { first = newest - 1 }
        }
        let window = stretches[first...]
        price = Price(window)
        points = window.reduce(0) { $0 + $1.points }
        step = first > 0 ? window.first?.start : nil
    }

    /// Whether every one of the stretches took much less than the price says, or every one much more and none too much more.
    private static func isStep(_ stretches: ArraySlice<Stretch>, from price: Price) -> Bool {
        stretches.allSatisfy { price.points($0) > departure * $0.points }
            || stretches.allSatisfy { price.points($0) * departure < $0.points && $0.points <= price.points($0) * widestStep }
    }

    /// The pieces taken together, oldest first, until each stretch holds a point. What is left at the end is none yet. A
    /// stretch with under a cent of work is left out, because its points say nothing of what work takes.
    private static func stretches(_ pieces: [Stretch]) -> [Stretch] {
        var stretches: [Stretch] = [], open: Stretch?
        for piece in pieces {
            var stretch = open ?? Stretch(start: piece.start)
            stretch.points += piece.points
            stretch.main += piece.main
            stretch.sonnet += piece.sonnet
            open = Meters.holds(stretch.points, 1) ? nil : stretch
            if open == nil { stretches.append(stretch) }
        }
        return stretches.filter { $0.dollars >= Meters.leastAmount }
    }
}

extension PriceWindow.Price {
    /// The points that the price says a stretch takes.
    func points(_ stretch: PriceWindow.Stretch) -> Double {
        stretch.main / dollars(.main) + stretch.sonnet / dollars(.sonnet)
    }

    /// The price over the stretches, or none under two points.
    ///
    /// Least squares gives the points of a dollar of each column: over the stretches, points = a x main + b x sonnet. The
    /// two stand when each column's work, less what of it goes along with the other's, still holds a point. Under that,
    /// the noise of the meter would set them, so the weight between the columns is assumed, and all the dollars, Sonnet's by
    /// that weight, go over all the points.
    init?(_ stretches: ArraySlice<PriceWindow.Stretch>) {
        func sum(_ of: (PriceWindow.Stretch) -> Double) -> Double { stretches.reduce(0) { $0 + of($1) } }
        let points = sum(\.points), main = sum(\.main), sonnet = sum(\.sonnet)
        guard Meters.holds(points, Meters.fewestPoints) else { return nil }

        let (mm, ss, ms) = (sum { $0.main * $0.main }, sum { $0.sonnet * $0.sonnet }, sum { $0.main * $0.sonnet })
        let (mp, sp) = (sum { $0.main * $0.points }, sum { $0.sonnet * $0.points })
        let apart = mm * ss - ms * ms
        if stretches.count >= 3, apart > 0 {
            let (a, b) = ((mp * ss - sp * ms) / apart, (sp * mm - mp * ms) / apart)
            if (apart / ss).squareRoot() * a >= 1, (apart / mm).squareRoot() * b >= 1 {
                self = .apart(main: 1 / a, sonnet: 1 / b)
                return
            }
        }
        self = .assumed(main: (main + PriceWindow.sonnetWeight * sonnet) / points, fewer: sonnet < main ? .sonnet : .main)
    }
}
