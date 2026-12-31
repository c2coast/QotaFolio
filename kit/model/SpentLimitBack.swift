import Foundation

/// That a limit which had reached 100 percent is back: the condition of the alert "a spent limit
/// is back". The newest reading of one account reads the limit below 100, and is the first to find it
/// back since a reading read it at 100. A dip of a point or less before the reset's time is not back, and
/// the limit is still spent after it. A limit back from the reset's time on came back at its reset, and one
/// back before it by a banked reset, whatever reset time the reading names, save just before that time;
/// `newest(in:)` says why.
///
/// It is the account, the limit, the reset of the occurrence it was spent in, and how it came
/// back, so one event is one value however often it is worked out. A week that a banked reset brings
/// back, spent again, and back at its reset is two values. Two banked resets before one reset are one
/// value, so the alert tells the first alone.
public struct SpentLimitBack: Hashable, Sendable {
    public let account: AccountID
    public let limit: Limit.Kind
    /// The reset of the occurrence the limit was spent in.
    public let spentUntil: ResetTime
    public let how: How

    public init(account: AccountID, limit: Limit.Kind, spentUntil: ResetTime, how: How) {
        (self.account, self.limit, self.spentUntil, self.how) = (account, limit, spentUntil, how)
    }

    public enum How: Hashable, Sendable {
        /// Its reset came.
        case reset
        /// Its points were given back before its reset's time, as a banked reset gives them.
        case banked
    }
}
