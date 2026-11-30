import Foundation
import struct Kit.SentReading
import QotaFolioCore

/// One attempt to read one account's usage.
///
/// The task owns the whole attempt: the vault read, the GET, the settlement and the report.
/// Cancelling the task cancels the HTTP request with it, because the request is joined through a
/// cancellation handler rather than tracked in a side table. `isSettled` is the one latch that
/// decides the race between the request finishing and its ceiling expiring; whichever arrives
/// first sets it inside a single actor turn, and the loser returns.
nonisolated struct FlightHandle: Sendable {
    let id: UInt64
    let task: Task<Void, Never>
    let timeoutTask: Task<Void, Never>
    /// What made the app ask, and when, by the wall and by the poll clock: the asking the Recorder
    /// keeps begins here.
    let trigger: PollTrigger
    let askedAt: Date
    let startedAt: PollInstant
    var latestGETStartedAt: Date?
    /// The provider's newest answer in this flight, whole. A retry after a 401 replaces it.
    var answer: Data?
    var isSettled: Bool
}

/// Which attempt a result belongs to.
///
/// The flight identifier is minted from one monotonic counter for the whole engine, so a key
/// names at most one flight that will ever exist. `retireFlight` clears `inFlight` and the
/// account's current flight is what `currentState` compares against, so a lineage generation
/// here would be a second latch on a question the first one already answers exactly.
nonisolated struct FlightKey: Sendable {
    let account: AccountID
    let flight: UInt64
}

nonisolated enum FlightOutcome: Sendable {
    case success(reading: SentReading, attemptedAt: Date)
    case providerFailure(error: UsageProviderError, attemptedAt: Date)
    case vaultFailure(error: TokenVaultError, attemptedAt: Date?)
    case authorizationRejected(revision: CredentialRevision, attemptedAt: Date)
    case temporaryFailure(attemptedAt: Date?)
}

nonisolated struct AccountState {
    var config: AccountConfig
    /// When the account's newest reading came, by the poll clock.
    var readAt: PollInstant? = nil
    var lastRequestStartedAt: PollInstant? = nil
    var inFlight: FlightHandle? = nil
    /// Which version of this account the engine is holding, as the store last told it. The
    /// engine never mints one and never bumps one: what an account *is* is the store's
    /// question, and an engine that answered it too would be a second opinion.
    var epoch: UInt64
    /// The server's own instruction after a 429. Never bypassed: a local network change is no
    /// evidence that a provider's rate limit expired.
    var rateLimitBackoffUntil: PollInstant? = nil
    /// The consecutive-failure widening, mirrored from `PollingPolicy.failureBackoff`. Bypassable
    /// exactly once per streak by a genuine network restoration.
    var failureBackoffUntil: PollInstant? = nil
    var networkRestoreBypassSpent: Bool = false
    var rateLimitPenalty: Duration? = nil
    var lastHeaderlessRateLimitAt: PollInstant? = nil
    var consecutiveFailures: Int = 0
    var authorizationRejectedRevision: CredentialRevision? = nil
    var lineageRevision: CredentialRevision? = nil
    var lastAttemptAt: Date? = nil
    var lastSuccessAt: Date? = nil
    var phase: AccountPollPhase

    /// The earliest instant any trigger may start a request, whatever the reason for the wait.
    var backoffUntil: PollInstant? {
        switch (rateLimitBackoffUntil, failureBackoffUntil) {
        case (.some(let rateLimit), .some(let failure)):
            max(rateLimit, failure)
        case (.some(let rateLimit), .none):
            rateLimit
        case (.none, .some(let failure)):
            failure
        case (.none, .none):
            nil
        }
    }
}

nonisolated extension AccountState {
    /// The account after its credentials were replaced. Everything the old lineage earned about
    /// *this account* leaves with it; everything the provider still enforces against the machine
    /// stays. Written as a mutation of the old state so a field added later carries forward
    /// unless someone decides otherwise here.
    static func recreatedForLineageReset(
        from old: AccountState,
        epoch: UInt64,
        lineageRevision: CredentialRevision
    ) -> AccountState {
        var reset = old
        reset.readAt = nil
        reset.inFlight = nil
        reset.epoch = epoch
        // The provider's rate limit outlives our credentials; the failure streak does not. The
        // reset declares the old streak irrelevant, so its backoff leaves with it.
        reset.failureBackoffUntil = nil
        reset.networkRestoreBypassSpent = false
        reset.consecutiveFailures = 0
        reset.authorizationRejectedRevision = nil
        reset.lineageRevision = lineageRevision
        reset.lastSuccessAt = nil
        reset.phase = .waitingForFirstSnapshot
        return reset
    }
}
