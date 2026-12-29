import Foundation
import Kit
import QotaFolioModel

nonisolated enum VaultCommitError: Error, Sendable {
    case addWouldOverwriteExistingCredential
    case invalidTokenSet
    case envelopeEncodingFailed
}

/// One sign-in being stored: which attempt holds the account's slot, and the generation it began in.
nonisolated struct StoreAttempt: Sendable {
    let id: UUID
    let generation: UInt64
}

extension QotaFolioTokenVault {
    /// Signs in through `acquirer`, and keeps the sign-in it brings as the account's.
    ///
    /// An account has one attempt at a time: a second is refused with `.credentialStoreInProgress`. An attempt holds the
    /// account's slot under an id of its own, and every exit clears the slot only while it still holds that id.
    ///
    /// `report` is a main-actor closure, so each phase is awaited where it happens and arrives in order, and the caller
    /// sets its own state in it directly. `.storing` is reported before the write.
    ///
    /// A cancellation is looked for when the acquirer returns, and again once `.storing` is reported. Nothing suspends
    /// after that, so a later cancellation lets the write finish. The write has a revision of its own, by which a refresh
    /// that was in the air finds that it lost.
    public func performStore(
        _ request: CredentialStoreRequest,
        using acquirer: any OAuthTokenAcquirer,
        report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void
    ) async throws -> CredentialStoreReceipt {
        guard activeStore[request.accountID] == nil else {
            throw TokenVaultError.credentialStoreInProgress
        }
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
        defer { finishStoreAttempt(attempt, accountID: request.accountID) }

        let tokens = try await acquirer.acquireTokens(report: report)
        try Task.checkCancellation()
        await report(.storing)
        try Task.checkCancellation()

        guard activeStore[request.accountID]?.id == attempt.id else {
            assertionFailure("A credential store attempt lost ownership of its slot.")
            throw TokenVaultError.accountRemoved
        }
        guard generation(for: request.accountID) == attempt.generation else {
            throw TokenVaultError.accountRemoved
        }
        guard tokens.provider == request.provider else {
            throw TokenVaultError.providerMismatch
        }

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

        let revision = CredentialRevision(rawValue: UUID())
        let envelope = try StoredTokenEnvelope(
            issued: tokens,
            provider: request.provider,
            revision: revision,
            receivedAt: now()
        )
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
            revision: revision,
            lineage: DiagLineage(parent: nil, expiresAt: envelope.expiresAt)
        )
        return CredentialStoreReceipt(
            accountID: request.accountID,
            provider: request.provider,
            revision: revision
        )
    }

    private func finishStoreAttempt(_ attempt: StoreAttempt, accountID: AccountID) {
        guard let current = activeStore[accountID] else {
            assertionFailure("A credential store attempt slot disappeared before scope exit.")
            return
        }
        guard current.id == attempt.id else {
            assertionFailure("A credential store attempt tried to clear a newer slot.")
            return
        }
        activeStore.removeValue(forKey: accountID)
    }
}
