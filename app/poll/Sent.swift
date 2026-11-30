import Foundation
import Kit
import QotaFolioModel

/// A sent reading as the old tree's snapshot, which the card's face and `qota status` read until P12
/// moves them onto Kit's values: every limit as sent with its severity, the plan, the extra usage and
/// the credits. The parsers read each answer into a sent reading, and the Recorder keeps it.
///
/// The old tree's snapshot has no label. So a labelled limit goes back into a snapshot as a limit on a
/// model named by its label, which the old tree shows by that name and never reads as the week.

nonisolated extension Kit.AccountID {
    /// The app's account, as Kit and the store name it: the UUID, upper case.
    public init(_ id: QotaFolioModel.AccountID) {
        self.init(id.rawValue.uuidString)
    }
}

nonisolated extension QotaFolioModel.AccountID {
    /// The app's account a Kit id names, absent for an id that is no UUID.
    public init?(_ id: Kit.AccountID) {
        guard let uuid = UUID(uuidString: id.rawValue) else { return nil }
        self.init(rawValue: uuid)
    }
}

nonisolated extension UsageSnapshot {
    /// The snapshot a reading of an account of this provider was sent as.
    public init(_ sent: SentReading, provider: AccountProvider) {
        self.init(
            provider: provider,
            readings: sent.limits.map { limit in
                UsageReading(scope: limit.kind.name, period: UsagePeriod(limit.kind.period),
                             window: UsageWindow(usedPercent: limit.used, resetsAt: limit.resets, severity: limit.severity.map(UsageSeverity.init)))
            },
            planName: sent.plan,
            extraUsage: sent.extraUsage.map {
                ExtraUsage(isEnabled: $0.isEnabled, monthlyLimit: $0.monthlyLimit, usedCredits: $0.usedCredits, utilization: $0.utilization, currency: $0.currency)
            },
            credits: sent.credits.map { UsageCredits(count: $0.count, dollars: $0.dollars) },
            fetchedAt: sent.at)
    }
}

nonisolated extension UsagePeriod {
    init(_ period: Limit.Period) {
        switch period {
        case .session: self = .session
        case .week: self = .weekly
        case .other(let seconds): self = .other(seconds: seconds)
        }
    }
}

nonisolated extension UsageSeverity {
    init(_ severity: SentReading.Severity) {
        switch severity {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
        }
    }
}
