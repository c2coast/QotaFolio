import Foundation

/// An estimate whose work has ended, as the next ones learn from it: what was said, what it took, and the range that was printed.
/// Its loop said that the work was over: no run tells a later part of one work from the next work. `EstimateRow` gives it, by what an account can hold against what: it says nothing of what the session did itself.
public struct EndedEstimate: Sendable, Equatable {
    public let endedAt: Date
    /// In the engine's unit of work.
    public let said: Double, took: Double
    /// The two ends of the range, in times what was said.
    public let ends: ClosedRange<Double>

    /// Nil when nothing was said or taken: there is no miss then.
    public init?(endedAt: Date, said: Double, took: Double, ends: ClosedRange<Double>) {
        guard said > 0, took > 0 else { return nil }
        (self.endedAt, self.said, self.took, self.ends) = (endedAt, said, took, ends)
    }

    // Two sums of the same work differ in their last digits.
    var isAbove: Bool { took / said > ends.upperBound + 1e-9 }
    var isBelow: Bool { took / said < ends.lowerBound - 1e-9 }
    /// Whether it took less than the likely figure.
    var isUnder: Bool { took / said < 1 - 1e-9 }
}
