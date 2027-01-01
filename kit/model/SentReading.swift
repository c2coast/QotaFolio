import Foundation

/// A reading whole, as the provider sent it: every limit with its amount and its reset as sent and
/// its severity where there is one, the plan, the extra usage and the credits. The Recorder keeps
/// it, and the Engine reads it as a `Reading`.
public struct SentReading: Hashable, Sendable {
    public let account: AccountID
    /// When the provider's numbers were true.
    public let at: Date
    /// In the order the provider sent them, one of each kind: of two of one kind, the one more used
    /// stands, in the place of the first, as version 1.4.0's parsers kept it. The Recorder keeps the
    /// provider's answer, all but the email addresses in it, so the other is not lost.
    public let limits: [Limit]
    /// The plan's name as the provider printed it, such as "Pro 20x".
    public let plan: String?
    public let extraUsage: ExtraUsage?
    public let credits: Credits?

    public init(account: AccountID, at: Date, limits: [Limit], plan: String? = nil, extraUsage: ExtraUsage? = nil, credits: Credits? = nil) {
        (self.account, self.at, self.plan, self.extraUsage, self.credits) = (account, at, plan, extraUsage, credits)
        self.limits = Kit.Limit.Kind.onePerKind(limits, \.kind, \.used)
    }

    /// One limit as sent.
    public struct Limit: Hashable, Sendable {
        public let kind: Kit.Limit.Kind
        /// The percent used, unclamped and unrounded.
        public let used: Double
        /// The reset to the second the provider sent, absent when it sent none.
        public let resets: Date?
        public let severity: Severity?

        public init(kind: Kit.Limit.Kind, used: Double, resets: Date?, severity: Severity? = nil) {
            (self.kind, self.used, self.resets, self.severity) = (kind, used, resets, severity)
        }
    }

    /// The provider's own word for how near a limit is.
    public enum Severity: String, Hashable, Sendable, CaseIterable {
        case normal, warning, critical
    }

    /// Overage spend against a monthly cap, in the provider's currency.
    public struct ExtraUsage: Hashable, Sendable {
        public let isEnabled: Bool
        public let monthlyLimit: Double?
        public let usedCredits: Double
        public let utilization: Double?
        public let currency: String?

        public init(isEnabled: Bool, monthlyLimit: Double?, usedCredits: Double, utilization: Double?, currency: String?) {
            (self.isEnabled, self.monthlyLimit, self.usedCredits, self.utilization, self.currency) = (isEnabled, monthlyLimit, usedCredits, utilization, currency)
        }
    }

    /// Prepaid credits, and their value in dollars where it is known.
    public struct Credits: Hashable, Sendable {
        public let count: Int
        public let dollars: Double?

        public init(count: Int, dollars: Double?) {
            (self.count, self.dollars) = (count, dollars)
        }
    }

    /// The reading as the Engine reads it. Each percent is held in hundredths and clamped to 0 to
    /// 100, as version 1.0.0 wrote its trace, and each reset is to the minute.
    public var reading: Reading {
        Reading(account: account, at: at, limits: limits.map { limit in
            let hundredths = limit.used.isFinite ? Int(max(0, min(10_000, (limit.used * 100).rounded()))) : 0
            return Kit.Limit(kind: limit.kind, used: Percent(basisPoints: hundredths)!, resets: limit.resets.map(ResetTime.init))
        }, creditsUsed: extraUsage?.usedCredits)
    }

    /// Whether any limit reads otherwise than in an earlier reading: a limit came or went, or its
    /// amount or its reset changed. The plan, the extra usage and the credits are not limits.
    public func movesALimit(from earlier: SentReading) -> Bool {
        func key(_ limits: [Limit]) -> [Kit.Limit.Kind: [Double?]] {
            Dictionary(uniqueKeysWithValues: limits.map { ($0.kind, [$0.used, $0.resets?.timeIntervalSince1970]) })
        }
        return key(limits) != key(earlier.limits)
    }
}
