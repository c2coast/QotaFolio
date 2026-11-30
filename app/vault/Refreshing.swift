import Foundation
import QotaFolioCore

/// The one refresh in the air for an account, which every caller that asks while it flies joins.
nonisolated struct RefreshFlight: Sendable {
    let id: UUID
    let task: Task<ValidAccessToken, any Error>
}

nonisolated struct RefreshResponseSummary: Sendable {
    let httpStatus: Int
    let bodyByteCount: Int
}

/// What one refresh attempt found, or did.
private nonisolated enum RefreshPreparedResult: Sendable {
    /// Nothing needed rotating — or another flight rotated first, and this is what it wrote.
    case current(StoredTokenEnvelope)
    /// This flight rotated the credential, and this is the envelope it stored.
    case committed(envelope: StoredTokenEnvelope, response: RefreshResponseSummary)
    /// The provider refused the lineage. Reconnecting is the only way back.
    case lineageRejected(
        revision: CredentialRevision,
        provider: AccountProvider,
        response: RefreshResponseSummary
    )
}

extension QotaFolioTokenVault {
    nonisolated enum RefreshMode: Sendable {
        /// The credential is near its deadline, and nothing has refused it yet.
        case proactive
        /// The provider refused this revision with a 401.
        case forced(rejectedRevision: CredentialRevision)
    }

    func refresh(
        accountID: AccountID,
        mode: RefreshMode
    ) async throws -> ValidAccessToken {
        if let existing = inFlightRefresh[accountID] {
            return try await joinFlight(existing.task)
        }

        let flightID = UUID()
        let startGeneration = generation(for: accountID)
        let task = Task {
            try await self.executeRefresh(
                accountID: accountID,
                mode: mode,
                flightID: flightID,
                startGeneration: startGeneration
            )
        }
        inFlightRefresh[accountID] = RefreshFlight(id: flightID, task: task)
        // `joinFlight` and not `try await task.value`: a cancelled caller leaves at once instead
        // of staying suspended for as long as the flight takes — bounded, if the join is bare,
        // only by the 60-second request timeout, which is thirty times the termination drain
        // deadline.
        return try await joinFlight(task)
    }

    private func executeRefresh(
        accountID: AccountID,
        mode: RefreshMode,
        flightID: UUID,
        startGeneration: UInt64
    ) async throws -> ValidAccessToken {
        defer { finishRefresh(flightID: flightID, accountID: accountID) }

        let prepared = try await prepareRefresh(
            accountID: accountID,
            mode: mode,
            startGeneration: startGeneration
        )

        switch prepared {
        case .current(let envelope):
            return envelope.token

        case .committed(let envelope, let response):
            // This await spans the catalog's durable commit as well as the MainActor
            // hop, so the rotation this flight performed is on the device before the token
            // that rotation produced is handed to anyone.
            await sink.recordConnected(accountID, revision: envelope.revision)
            try accountSurvivedTheReport(accountID, generation: startGeneration)
            emit(
                operation: .refresh,
                outcome: .ok,
                accountID: accountID,
                provider: envelope.provider,
                code: "refresh.rotated",
                revision: envelope.revision,
                httpStatus: response.httpStatus,
                bodyByteCount: response.bodyByteCount
            )
            return envelope.token

        case .lineageRejected(let revision, let provider, let response):
            await sink.recordNeedsReauthentication(accountID, failedRevision: revision)
            try accountSurvivedTheReport(accountID, generation: startGeneration)
            emit(
                operation: .refresh,
                outcome: .permanent,
                accountID: accountID,
                provider: provider,
                code: "refresh.lineage.rejected",
                revision: revision,
                httpStatus: response.httpStatus,
                bodyByteCount: response.bodyByteCount
            )
            throw TokenVaultError.reauthenticationRequired(failedRevision: revision)
        }
    }

    /// The last check before a refresh result crosses the vault's API.
    ///
    /// Reporting to the sink spans a MainActor hop and a durable catalog commit, and the vault is
    /// an actor: a `deleteTokens` for this account can run inside that window. Handing a token
    /// back for an account the user has just removed is the outcome worth a check here, and the
    /// lifecycle generation is what records a removal. The sink hop is nonthrowing, so
    /// cancellation has to be observed explicitly too.
    ///
    /// The generation is the whole check. A credential that changed under this flight is not a
    /// reason to withhold a token that was valid when it was written: the caller's next 401 asks
    /// for the current credential and gets it.
    private func accountSurvivedTheReport(
        _ accountID: AccountID,
        generation startGeneration: UInt64
    ) throws {
        try Task.checkCancellation()
        guard generation(for: accountID) == startGeneration else {
            throw TokenVaultError.accountRemoved
        }
    }

    /// Reads the credential, decides whether it needs rotating, and rotates it if it does.
    ///
    /// Every refresh secret and every raw response byte lives and dies inside this call. What it
    /// returns is an envelope this vault already stored, so nothing addressed to the provider
    /// outlives the request that carried it.
    private func prepareRefresh(
        accountID: AccountID,
        mode: RefreshMode,
        startGeneration: UInt64
    ) async throws -> RefreshPreparedResult {
        try Task.checkCancellation()
        guard generation(for: accountID) == startGeneration else {
            throw TokenVaultError.accountRemoved
        }

        let source = try readEnvelope(accountID: accountID)
        switch mode {
        case .proactive:
            if now() < source.refreshDeadline {
                return .current(source)
            }
        case .forced(let rejectedRevision):
            if source.revision != rejectedRevision {
                return .current(source)
            }
        }

        let sourceRevision = source.revision
        let route: OAuthRefreshRoute = switch source.provider {
        case .anthropic: .anthropic
        case .openai: .openAI
        }
        let request = RefreshEgress.materialize(route, injecting: source.refreshToken)

        let body: Data
        let response: HTTPURLResponse
        do {
            (body, response) = try await transport.send(
                request,
                maxResponseBytes: CREDENTIAL_POST_MAX_BYTES
            )
            try Task.checkCancellation()
        } catch {
            try Task.checkCancellation()
            emit(
                operation: .refresh,
                outcome: .transient,
                accountID: accountID,
                provider: source.provider,
                code: "refresh.transport.failed",
                revision: sourceRevision
            )
            throw TokenVaultError.temporarilyUnavailable
        }
        let responseReceivedAt = now()
        let responseSummary = RefreshResponseSummary(
            httpStatus: response.statusCode,
            bodyByteCount: body.count
        )

        guard generation(for: accountID) == startGeneration else {
            throw TokenVaultError.accountRemoved
        }
        let current: StoredTokenEnvelope
        do {
            current = try readEnvelope(accountID: accountID)
        } catch TokenVaultError.credentialUnavailable {
            throw TokenVaultError.accountRemoved
        }
        // Another flight rotated underneath this one while the POST was in the air. Its result is
        // the live credential and this one's is already stale, so this flight abandons what it was
        // about to write rather than overwriting a newer rotation with an older one.
        guard current.revision == sourceRevision else {
            return .current(current)
        }
        guard current.provider == source.provider else {
            throw TokenVaultError.providerMismatch
        }

        guard let decoder = refreshDecoders[source.provider],
              decoder.provider == source.provider else {
            throw TokenVaultError.providerMismatch
        }

        let delta: OAuthTokenRefreshDelta
        do {
            delta = try decoder.decodeRefreshResponse(
                status: response.statusCode,
                body: body
            )
        } catch let refreshError as TokenRefreshError {
            switch refreshError {
            case .transient:
                emit(
                    operation: .refresh,
                    outcome: .transient,
                    accountID: accountID,
                    provider: source.provider,
                    code: "refresh.decoder.transient",
                    revision: sourceRevision,
                    httpStatus: response.statusCode,
                    bodyByteCount: body.count
                )
                throw TokenVaultError.temporarilyUnavailable
            case .permanent(let failure):
                guard failure.provider == source.provider else {
                    throw TokenVaultError.providerMismatch
                }
                return .lineageRejected(
                    revision: current.revision,
                    provider: current.provider,
                    response: responseSummary
                )
            }
        } catch {
            emit(
                operation: .refresh,
                outcome: .transient,
                accountID: accountID,
                provider: source.provider,
                code: "refresh.decoder.invalid",
                revision: sourceRevision,
                httpStatus: response.statusCode,
                bodyByteCount: body.count
            )
            throw TokenVaultError.temporarilyUnavailable
        }

        let rotated: StoredTokenEnvelope
        do {
            rotated = try current.rotated(by: delta, receivedAt: responseReceivedAt)
        } catch TokenVaultError.providerMismatch {
            throw TokenVaultError.providerMismatch
        } catch {
            throw TokenVaultError.temporarilyUnavailable
        }

        let data: Data
        do {
            data = try StoredTokenCoder.encode(rotated)
        } catch {
            throw TokenVaultError.temporarilyUnavailable
        }
        try writeData(
            data,
            reference: CredentialReference(accountID: accountID),
            accountID: accountID
        )

        return .committed(envelope: rotated, response: responseSummary)
    }

    private func finishRefresh(flightID: UUID, accountID: AccountID) {
        guard let current = inFlightRefresh[accountID] else { return }
        guard current.id == flightID else {
            assertionFailure("A refresh flight tried to clear a newer slot.")
            return
        }
        inFlightRefresh.removeValue(forKey: accountID)
    }
}

private nonisolated extension RefreshLineageFailure {
    var provider: AccountProvider {
        switch self {
        case .anthropicInvalidGrant:
            .anthropic
        case .openAIInvalidGrant,
             .openAIRefreshTokenExpired,
             .openAIRefreshTokenInvalidated,
             .openAIRefreshTokenReused:
            .openai
        }
    }
}
