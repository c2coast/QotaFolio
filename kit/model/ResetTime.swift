import Foundation

/// When a limit resets, on the minute.
///
/// A provider names one reset a second apart from one answer to the next: the frozen record holds
/// 1764190799 for the week beside 1764190800 for Fable. A reset is a minute, so a reset time is
/// made on the nearest minute, and two reset times are the same when they are equal.
public struct ResetTime: Hashable, Sendable {
    public let instant: Date

    /// The step to which a reset time is kept: a minute.
    private static let step: TimeInterval = 60

    /// Half of that step, which is how far the instant a provider sent can lie from the kept time.
    static let halfStep = step / 2

    /// The nearest minute to the instant a provider sent.
    public init(_ sent: Date) {
        instant = Date(timeIntervalSince1970: (sent.timeIntervalSince1970 / Self.step).rounded(.toNearestOrEven) * Self.step)
    }
}
