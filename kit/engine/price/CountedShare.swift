import Foundation

/// What share of their use the provider counted on a plan's limits at a moment: all of it, but for the times that it said otherwise.
/// A price learned in such a time is wrong on the day it ends, by as much as the share, so it is learned as on an ordinary day
/// and then said for the moment it is asked at. The last reading can be hours older than that, on an account with no work.
///
/// A time goes into the table when the provider gives it. One that is not in it, that ends on another day than it said, or that
/// the provider does not give to an account, is followed as any change is, by the work after it: `Stretch` says how.
enum CountedShare {
    private static let times: [(from: Double, to: Double, share: Double)] = [
        // 21 December 2026, 19:00 UTC, to 4 January 2027, 00:00 UTC.
        // https://support.claude.com/en/articles/19096155-holiday-2026-usage-promotion
        (1_797_879_600, 1_799_020_800, 0.5),
    ]

    /// `moment` is in seconds since 1970.
    static func at(_ moment: Double) -> Double {
        times.first { moment >= $0.from && moment < $0.to }?.share ?? 1
    }

    /// When the time ends in which use counts by half, if that is so at `moment`.
    static func halfUntil(at moment: Double) -> Double? {
        times.first { moment >= $0.from && moment < $0.to && $0.share == 0.5 }?.to
    }
}
