import Foundation
import Kit
import QotaFolioModel

/// A poll's snapshot as Kit keeps it, and back: every limit as sent with its severity, the plan, the
/// extra usage and the credits. The Recorder keeps the one, and the card's face reads the other, so a
/// snapshot that goes into the store comes back whole.
///
/// The old tree's snapshot has no label: its parser drops a kind it does not know unless the kind
/// names a model. So a snapshot gives no labelled limit, and a labelled limit goes back into a
/// snapshot as a limit on a model named by its label, which the old tree shows by that name and
/// never reads as the week.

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

nonisolated extension SentReading {
    /// The snapshot of one poll of an account, each limit in the snapshot's order.
    public init(_ snapshot: UsageSnapshot, of account: QotaFolioModel.AccountID) {
        self.init(
            account: Kit.AccountID(account), at: snapshot.fetchedAt,
            limits: snapshot.readings.map { reading in
                SentReading.Limit(kind: Kit.Limit.Kind(model: reading.scope, period: Kit.Limit.Period(reading.period)), used: reading.window.usedPercent,
                                  resets: reading.window.resetsAt, severity: reading.window.severity.map(SentReading.Severity.init))
            },
            plan: snapshot.planName,
            extraUsage: snapshot.extraUsage.map {
                .init(isEnabled: $0.isEnabled, monthlyLimit: $0.monthlyLimit, usedCredits: $0.usedCredits, utilization: $0.utilization, currency: $0.currency)
            },
            credits: snapshot.credits.map { .init(count: $0.count, dollars: $0.dollars) })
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

nonisolated extension Limit.Period {
    init(_ period: UsagePeriod) {
        switch period {
        case .session: self = .session
        case .weekly: self = .week
        case .other(let seconds): self = .other(seconds: seconds)
        }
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

nonisolated extension SentReading.Severity {
    init(_ severity: UsageSeverity) {
        switch severity {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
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
