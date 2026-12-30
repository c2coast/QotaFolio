import Foundation
import Kit

nonisolated enum VaultCommitError: Error, Sendable {
    case addWouldOverwriteExistingCredential
    case invalidTokenSet
    case envelopeEncodingFailed
}

/// One sign-in on its way into the vault: which attempt holds the account's place, and the generation it began in.
nonisolated struct StoreAttempt: Sendable {
    let id: UUID
    let generation: UInt64
}

extension QotaFolioTokenVault {
    /// Signs in through `acquirer`, asks `admit` whether the sign-in it brings may be kept, and keeps it as the account's.
    ///
    /// `admit` runs between the tokens and the item, on the main actor, with the access half of the new sign-in:
    /// `SignInAttempts` asks there whose account it is. Until it returns nothing is written, so whatever it throws, and every
    /// cancellation up to then, leaves the account the sign-in it had. With no `admit` every sign-in is kept.
    ///
    /// When a grant arrived and is not kept, for whatever reason, the vault asks `endsWhatIsNotKept` once, after `admit` has
    /// ended. True ends the grant at the provider. False drops it: its tokens were only ever in memory, so nothing can use
    /// it. The caller knows the list, so the rule is the caller's: `ProviderIdentityEnrollment.mayBeListed`.
    ///
    /// `report` is a main-actor closure, so each phase is awaited where it happens and arrives in order, and the caller
    /// sets its own state in it directly. `.storing` is reported once the sign-in is admitted. A cancellation from before
    /// that report stops the write. After it Escape and a quit cancel nothing, and only the account's removal does.
    ///
    /// An account has one attempt at a time, and the newest has the place. An attempt that was cancelled may take a while to
    /// notice, so a new one takes the place from it instead of waiting, and the old one can then write nothing. The write
    /// has a revision of its own, by which a refresh that was in the air finds that it lost.
    public func performStore(
        _ request: CredentialStoreRequest,
        using acquirer: any OAuthTokenAcquirer,
        report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void,
        admit: @MainActor @Sendable (ValidAccessToken) async throws -> Void = { _ in },
        endsWhatIsNotKept: @MainActor @Sendable () -> Bool = { false }
    ) async throws -> CredentialStoreReceipt {
        guard acquirer.provider == request.provider else {
            throw TokenVaultError.providerMismatch
        }

        // Before the person signs in: a grant with no item to keep it in would be one that nothing here could end.
        let reference = try reference(for: request.accountID)

        let attempt = StoreAttempt(
            id: UUID(),
            generation: generation(for: request.accountID)
        )
        activeStore[request.accountID] = attempt
        defer {
            if activeStore[request.accountID]?.id == attempt.id { activeStore[request.accountID] = nil }
        }

        let tokens = try await acquirer.acquireTokens(report: report)
        do {
            let envelope = try StoredTokenEnvelope(
                issued: tokens,
                provider: request.provider,
                revision: CredentialRevision(rawValue: UUID()),
                receivedAt: now()
            )
            try Task.checkCancellation()
            try await admit(envelope.token)
            await report(.storing)
            try Task.checkCancellation()
            // Nothing suspends from here to the write.
            guard activeStore[request.accountID]?.id == attempt.id else { throw CancellationError() }
            guard generation(for: request.accountID) == attempt.generation else {
                throw TokenVaultError.accountRemoved
            }
            return try write(envelope, for: request, to: reference)
        } catch {
            if await endsWhatIsNotKept() { end(tokens) }
            throw error
        }
    }

    private func write(
        _ envelope: StoredTokenEnvelope,
        for request: CredentialStoreRequest,
        to reference: CredentialReference
    ) throws -> CredentialStoreReceipt {
        let existingData = try readData(reference, accountID: request.accountID)
        switch request.purpose {
        case .add:
            guard existingData == nil else {
                assertionFailure("A fresh add would overwrite an existing credential.")
                throw VaultCommitError.addWouldOverwriteExistingCredential
            }
        case .reauthenticate:
            if let existingData,
               let existingEnvelope = try? StoredTokenCoder.decode(existingData),
               existingEnvelope.provider != request.provider {
                throw TokenVaultError.providerMismatch
            }
        }

        let data: Data
        do {
            data = try StoredTokenCoder.encode(envelope)
        } catch {
            throw VaultCommitError.envelopeEncodingFailed
        }

        try writeData(data, reference: reference, accountID: request.accountID)
        emit(
            operation: .performStore,
            outcome: .ok,
            accountID: request.accountID,
            provider: request.provider,
            code: "vault.store.committed",
            revision: envelope.revision,
            lineage: DiagLineage(parent: nil, expiresAt: envelope.expiresAt)
        )
        return CredentialStoreReceipt(
            accountID: request.accountID,
            provider: request.provider,
            revision: envelope.revision
        )
    }

    /// Ends at the provider a grant that was not kept, where the provider has a way to end one. It is a task of its own
    /// because the attempt that brought the grant may be cancelled, which would cancel the request with it, and because the
    /// person waits for the attempt's answer and not for the provider's.
    private func end(_ tokens: OAuthTokenSet) {
        guard let revoker = revokers[tokens.provider] else { return }
        let id = UUID()
        endings[id] = Task {
            await revoker.revoke(refreshToken: tokens.refreshToken)
            endings[id] = nil
        }
    }

    /// Waits until the provider has answered for each grant that is being ended. For the quit, which owns the deadline.
    public func awaitEndings() async {
        for ending in endings.values { await ending.value }
    }
}
