import Foundation
import Kit
import QotaFolioCore

/// One finished poll as an asking in Kit's words: what made the app ask, and how it ended, with a
/// reading or with the reason it has none.

nonisolated extension Asking {
    /// The asking a poll of an account was, from what the polling engine reported when it settled:
    /// the reading it adopted, or the phase its failure left the account in. Absent for a phase
    /// that is no failure with no reading, which no settled poll reports.
    public init?(account: QotaFolioModel.AccountID, at: Date, trigger: PollTrigger, took: Duration,
                 reading: SentReading?, phase: AccountPollPhase) {
        let outcome: Outcome
        if let reading {
            outcome = .reading(reading)
        } else if let reason = NoReading(phase) {
            outcome = .noReading(reason)
        } else {
            return nil
        }
        self.init(account: Kit.AccountID(account), at: at, trigger: Trigger(trigger), took: took, outcome: outcome)
    }
}

nonisolated extension NoReading {
    /// Why a poll that ended in this phase has no reading. Absent for the phases of an account whose
    /// poll did not fail.
    public init?(_ phase: AccountPollPhase) {
        switch phase {
        case .stale(let reason): self.init(reason)
        case .configurationFailure: self = .misconfigured
        case .suspendedForReauthentication: self = .needsSignIn
        case .current, .waitingForFirstSnapshot: return nil
        }
    }

    public init(_ reason: PollStaleReason) {
        switch reason {
        case .rateLimited: self = .rateLimited
        case .temporarilyUnavailable: self = .unavailable
        case .invalidPayload: self = .unreadableAnswer
        case .authorizationRejectedAfterRefresh: self = .signInRefused
        case .storageTemporarilyUnavailable: self = .keychainUnavailable
        case .credentialUnreadable: self = .signInUnreadable
        }
    }
}

nonisolated extension Asking.Trigger {
    /// The word the store keeps for what made the app ask. An asking for work is the pace's own, and is kept as
    /// `scheduled`: version 1.4.0 and every build since read the word strictly, and a word they do not know
    /// would stop them from opening the store.
    public init(_ trigger: PollTrigger) {
        switch trigger {
        case .scheduled, .work: self = .scheduled
        case .panelOpened: self = .panelOpened
        case .wake: self = .wake
        case .networkRestored: self = .networkRestored
        case .manual: self = .manual
        case .accountAdded: self = .accountAdded
        case .contextChanged: self = .contextChanged
        }
    }
}
