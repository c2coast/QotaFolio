import Foundation
import QotaFolioCore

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
        guard tokenProvider(tokens) == request.provider else {
            throw TokenVaultError.providerMismatch
        }

        let reference = CredentialReference(accountID: request.accountID)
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
            revision: revision
        )
        return CredentialStoreReceipt(
            accountID: request.accountID,
            provider: request.provider,
            revision: revision
        )
    }

    private func tokenProvider(_ tokens: OAuthTokenSet) -> AccountProvider {
        switch tokens {
        case .anthropic: .anthropic
        case .openai: .openai
        }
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
