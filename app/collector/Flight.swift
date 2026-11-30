import Foundation
import QotaFolioCore

extension UsagePollingEngine {
    // MARK: - One flight

    /// The trigger travels the whole flight because the GET at the end of it is built from the
    /// trigger: `ProviderNetworkConstraints` decides from it whether this poll may use a
    /// constrained or expensive network path. A retry after a 401 is the same poll, so it keeps
    /// the same answer.
    func runFlight(
        _ key: FlightKey,
        provider: any ProductionUsageProvider,
        trigger: PollTrigger
    ) async {
        let outcome = await executeFlight(key, provider: provider, trigger: trigger)
        if let outcome {
            await settleFlight(key, outcome: outcome)
        }
        finishFlight(key)
    }

    private func executeFlight(
        _ key: FlightKey,
        provider: any ProductionUsageProvider,
        trigger: PollTrigger
    ) async -> FlightOutcome? {
        guard let state = currentState(key) else { return nil }
        await reporter?.receive(report(state, isRefreshing: true, snapshot: .unchanged))
        guard isCurrent(key) else { return nil }
        if Task.isCancelled { return .temporaryFailure(attemptedAt: nil) }

        let token: ValidAccessToken
        do {
            token = try await vault.getValidToken(accountID: key.account)
        } catch {
            return vaultOutcome(error, key: key, attemptedAt: nil)
        }
        guard isCurrent(key) else { return nil }
        if Task.isCancelled { return .temporaryFailure(attemptedAt: nil) }
        clearRejectedRevisionIfSuperseded(key, revision: token.revision)

        let outcome = await attemptUsage(key, provider: provider, token: token, trigger: trigger)
        // A 401 on the first attempt is a question, not an answer: the token may simply have been
        // superseded. One refresh and one retry decide it.
        guard case .authorizationRejected(let revision, let attemptedAt) = outcome else {
            return outcome
        }
        return await recoverUnauthorized(
            key,
            provider: provider,
            rejectedRevision: revision,
            attemptedAt: attemptedAt,
            trigger: trigger
        )
    }

    /// One GET with one token: start it, join it, and read the answer into an outcome.
    ///
    /// `.authorizationRejected` here means only "the server refused this token". Whether that is
    /// recoverable is the caller's question, because it depends on whether the token has already
    /// been refreshed once.
    private func attemptUsage(
        _ key: FlightKey,
        provider: any ProductionUsageProvider,
        token: ValidAccessToken,
        trigger: PollTrigger
    ) async -> FlightOutcome? {
        let attemptedAt = clock.wallNow()
        recordGETStart(
            key,
            attemptedAt: attemptedAt
        )

        // The handle is a detached observation, so cancelling this task would not reach it on its
        // own. The cancellation handler is what stops the request on the wire, and it is all that
        // is needed: a cancelled GET that completes anyway returns a number into a flight that
        // is no longer the account's, and nobody reads it.
        let handle = provider.startUsageRequest(
            id: UsageRequestID(rawValue: UUID()),
            token: token,
            trigger: trigger
        )
        let reply = await withTaskCancellationHandler {
            await handle.reply()
        } onCancel: {
            handle.cancel()
        }
        recordAnswer(key, reply.answer)

        guard let state = currentState(key) else {
            return nil
        }
        if Task.isCancelled { return .temporaryFailure(attemptedAt: attemptedAt) }

        switch reply.result {
        case .success(let snapshot):
            guard snapshot.provider == state.config.provider,
                  snapshot.provider == provider.provider
            else {
                assertionFailure("usage snapshot provider tag mismatch")
                return .providerTagMismatch(attemptedAt: attemptedAt)
            }
            return .success(snapshot: snapshot, attemptedAt: attemptedAt)
        case .failure(.unauthorized):
            return .authorizationRejected(revision: token.revision, attemptedAt: attemptedAt)
        case .failure(let error):
            return .providerFailure(error: error, attemptedAt: attemptedAt)
        case .cancelled:
            return .temporaryFailure(attemptedAt: attemptedAt)
        }
    }

    private func recoverUnauthorized(
        _ key: FlightKey,
        provider: any ProductionUsageProvider,
        rejectedRevision: CredentialRevision,
        attemptedAt: Date,
        trigger: PollTrigger
    ) async -> FlightOutcome? {
        guard let state = currentState(key) else { return nil }
        // This exact credential has already been refused once and refreshed once. Asking again
        // would spend the user's rate limit proving the same thing.
        if state.authorizationRejectedRevision == rejectedRevision {
            return .authorizationRejected(revision: rejectedRevision, attemptedAt: attemptedAt)
        }

        let refreshed: ValidAccessToken
        do {
            refreshed = try await vault.refreshAfterUnauthorized(
                accountID: key.account,
                rejectedRevision: rejectedRevision
            )
        } catch {
            return vaultOutcome(error, key: key, attemptedAt: attemptedAt)
        }
        guard isCurrent(key) else { return nil }
        if Task.isCancelled { return .temporaryFailure(attemptedAt: attemptedAt) }

        return await attemptUsage(key, provider: provider, token: refreshed, trigger: trigger)
    }

    private func vaultOutcome(_ error: any Error, key: FlightKey, attemptedAt: Date?) -> FlightOutcome? {
        guard isCurrent(key) else { return nil }
        guard let vaultError = error as? TokenVaultError else {
            return .temporaryFailure(attemptedAt: attemptedAt)
        }
        return .vaultFailure(error: vaultError, attemptedAt: attemptedAt)
    }

    /// The single settlement gate. Whoever gets here first — the request or its ceiling — claims
    /// the flight inside one actor turn, before any suspension, so the other returns empty-handed.
    private func settleFlight(_ key: FlightKey, outcome: FlightOutcome) async {
        guard var state = currentState(key),
              var flight = state.inFlight,
              !flight.isSettled
        else { return }

        flight.isSettled = true
        flight.timeoutTask.cancel()
        state.inFlight = flight

        let failuresBefore = state.consecutiveFailures
        let snapshotDisposition: SnapshotDisposition?
        switch outcome {
        case .success(let snapshot, let attemptedAt):
            state.lastAttemptAt = attemptedAt
            state.lastSuccessAt = clock.wallNow()
            state.cache = (snapshot, clock.now())
            state.consecutiveFailures = 0
            state.authorizationRejectedRevision = nil
            state.phase = .current
            snapshotDisposition = .replaced(snapshot)

        case .providerTagMismatch(let attemptedAt):
            state.lastAttemptAt = attemptedAt
            state.phase = .configurationFailure
            snapshotDisposition = .unchanged

        case .providerFailure(let error, let attemptedAt):
            switch error {
            case .unauthorized:
                preconditionFailure("unauthorized must pass through the one recovery path")
            case .rateLimited(let retryAfter):
                state.lastAttemptAt = attemptedAt
                applyRateLimit(retryAfter, to: &state)
                let retryAt = state.backoffUntil.map(clock.wallDate(for:))
                state.phase = .stale(.rateLimited(retryAt: retryAt))
            case .temporarilyUnavailable:
                state.lastAttemptAt = attemptedAt
                state.consecutiveFailures += 1
                state.phase = .stale(.temporarilyUnavailable)
            case .invalidPayload:
                state.lastAttemptAt = attemptedAt
                state.consecutiveFailures += 1
                state.phase = .stale(.invalidPayload)
            case .configuration:
                // Both current providers throw `.configuration` only before `transport.send`.
                // The provider invocation happened, but no GET crossed the request boundary.
                state.phase = .configurationFailure
            }
            snapshotDisposition = .unchanged

        case .vaultFailure(let error, let attemptedAt):
            if let attemptedAt {
                state.lastAttemptAt = attemptedAt
            }
            switch error {
            case .credentialStoreInProgress:
                assertionFailure("credentialStoreInProgress is unreachable from polling")
                state.consecutiveFailures += 1
                state.phase = .stale(.temporarilyUnavailable)
                snapshotDisposition = .unchanged
            case .temporarilyUnavailable:
                state.consecutiveFailures += 1
                state.phase = .stale(.temporarilyUnavailable)
                snapshotDisposition = .unchanged
            case .storageTemporarilyUnavailable:
                state.consecutiveFailures += 1
                state.phase = .stale(.storageTemporarilyUnavailable)
                snapshotDisposition = .unchanged
            case .credentialUnavailable, .providerMismatch:
                state.phase = .configurationFailure
                snapshotDisposition = .unchanged
            case .credentialCorrupt:
                state.consecutiveFailures += 1
                state.phase = .stale(.credentialUnreadable)
                snapshotDisposition = .unchanged
            case .accountRemoved:
                snapshotDisposition = nil
            case .reauthenticationRequired:
                // No epoch of its own. The engine found out first, but what the account *is*
                // is still the store's question: this report puts the account in front of the
                // user, the catalog records that it needs signing in again, and the
                // reconciliation that follows mints the epoch and suspends. The flight this
                // outcome belongs to is already settled, so there is nothing left to invalidate.
                state.phase = .suspendedForReauthentication
                snapshotDisposition = .unchanged
            }

        case .authorizationRejected(let revision, let attemptedAt):
            state.authorizationRejectedRevision = revision
            state.lastAttemptAt = attemptedAt
            state.consecutiveFailures += 1
            state.phase = .stale(.authorizationRejectedAfterRefresh)
            snapshotDisposition = .unchanged

        case .temporaryFailure(let attemptedAt):
            if let attemptedAt {
                state.lastAttemptAt = attemptedAt
            }
            state.consecutiveFailures += 1
            state.phase = .stale(.temporarilyUnavailable)
            snapshotDisposition = .unchanged
        }

        // One place decides the failure backoff, so no failure mode can be added later that widens
        // the streak and forgets to widen the gate.
        if state.consecutiveFailures == 0 {
            state.failureBackoffUntil = nil
            state.networkRestoreBypassSpent = false
        } else if state.consecutiveFailures > failuresBefore {
            applyFailureBackoff(to: &state)
        }
        states[key.account] = state

        if let snapshotDisposition {
            // The settled flight is one asking: when it began, what made it, how long it took to
            // settle, and the provider's last answer in it.
            let asking = PollAsking(
                at: flight.askedAt,
                trigger: flight.trigger,
                took: clock.duration(from: flight.startedAt, to: clock.now()),
                answer: flight.answer
            )
            // `inFlight` deliberately remains installed through this awaited report. A later
            // caller joins the settled flight instead of starting a successor that could overtake
            // this report or overlap the owned request.
            await reporter?.receive(
                report(state, isRefreshing: false, snapshot: snapshotDisposition, asking: asking)
            )
        }
    }

    func flightTimedOut(_ key: FlightKey) async {
        guard !Task.isCancelled,
              let flight = currentFlight(key),
              !flight.isSettled
        else { return }

        // The attempt has had its ceiling. Claim the settlement first — that happens in one
        // actor turn, so a request completing this instant finds the flight already settled —
        // and only then cancel the task, which cancels the GET with it.
        await settleFlight(
            key,
            outcome: .temporaryFailure(attemptedAt: flight.latestGETStartedAt)
        )
        flight.task.cancel()
    }

    /// Clears the flight once its task is on its way out. `inFlight != nil` therefore means
    /// exactly "this account's attempt is still running", which is what every joiner reads.
    private func finishFlight(_ key: FlightKey) {
        guard var state = states[key.account],
              let flight = state.inFlight,
              flight.id == key.flight
        else { return }
        flight.timeoutTask.cancel()
        state.inFlight = nil
        states[key.account] = state
    }

    /// Drops a live attempt on the floor. The task is cancelled, which cancels the GET; a joiner
    /// already holds the task handle and unblocks when it returns.
    func retireFlight(in state: inout AccountState) {
        guard let flight = state.inFlight else { return }
        state.inFlight = nil
        flight.task.cancel()
        flight.timeoutTask.cancel()
    }
}
