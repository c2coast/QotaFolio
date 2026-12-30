import Dispatch
import Foundation
import Kit

/// The credentials, and the one thread that is allowed to wait on `securityd`.
///
/// This actor runs on its own `DispatchSerialQueue` rather than the default actor executor, for
/// the same reason the store writes on its own queue — and with more force than
/// that. Every `CredentialItemStore` call below is a synchronous `SecItemCopyMatching`,
/// `SecItemUpdate` or `SecItemDelete`: an XPC round trip to `securityd` that returns when
/// `securityd` decides, and that can wait on a locked keychain, on a user unlocking one, or on a
/// device that has not woken up. A file write blocks for milliseconds and has an upper bound you
/// can reason about. A Keychain call has neither.
///
/// Two costs come from leaving that on the cooperative pool, and the second is the one that hurts:
///
///  1. One pool thread is consumed for the duration, on a pool of roughly one thread per core that
///     is shared with every provider request.
///  2. **A blocked actor is not a suspended actor.** An `await` releases an actor; a blocking
///     syscall does not. While `securityd` is slow, every vault caller queues behind it with no
///     bound — the Collector's `getValidToken`, the add flow's `performStore`, and the quit's
///     `deleteTokens` and `endEveryGrant`. That is the mechanism that spends a termination budget,
///     and it is why every shutdown wait in this app needs a deadline that does not depend on
///     cancellation.
///
/// The private queue does not make a Keychain call interruptible — nothing can. It confines the
/// blocking to one dedicated thread that exists for exactly this purpose, as the store's writes are
/// confined to its own queue.
///
/// Serial does not mean the vault decides the order of its callers: Swift makes no promise about
/// the order in which concurrent calls to an actor are serviced, whatever executor it runs on.
/// Ordering here comes from `CredentialRevision` and the per-account flight and store latches.
///
/// This file holds the vault's state, the tokens it hands out, and the reads and writes of one
/// item that every part of it shares. Each part is a file of its own: storing a new sign-in in
/// `Storing.swift`, a refresh in `Refreshing.swift`, the sweep at launch in `Sweep.swift`, and the
/// end of a grant in `Removal.swift`. What an envelope holds and how it changes is
/// `EnvelopeRules.swift`, and its bytes are `StoredTokenEnvelope.swift`.
public actor QotaFolioTokenVault {
    private let queue = DispatchSerialQueue(
        label: "net.c2coast.QotaFolio.token-vault",
        qos: .userInitiated
    )

    public nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    let itemStore: any CredentialItemStore
    let revokers: [Provider: any GrantRevoking]
    let transport: any HTTPTransport
    let now: @Sendable () -> Date
    let sink: any AccountAuthorizationStateSink
    let log: (any RedactingLog)?

    var inFlightRefresh: [AccountID: RefreshFlight] = [:]
    var activeStore: [AccountID: StoreAttempt] = [:]
    /// The grants that were not kept and are being ended at their provider. See `end` in `Storing.swift`.
    var endings: [UUID: Task<Void, Never>] = [:]
    var lifecycleGeneration: [AccountID: UInt64] = [:]

    /// Every edge is handed in, and none has a default: the item store the sign-ins live in, the
    /// network a refresh and a revoke go out on, the clock, the catalog that hears what became of
    /// each account's authorization, and each provider's way to end a grant. A provider whose folder
    /// names no revoke address has no revoker. How each provider's sign-in is kept and refreshed is
    /// what its folder gives, through `ProviderSignIn.all`.
    public init(
        itemStore: any CredentialItemStore,
        transport: any HTTPTransport,
        now: @Sendable @escaping () -> Date,
        sink: any AccountAuthorizationStateSink,
        log: (any RedactingLog)?,
        revokers: [Provider: any GrantRevoking]
    ) {
        self.itemStore = itemStore
        self.transport = transport
        self.now = now
        self.sink = sink
        self.log = log
        self.revokers = revokers
    }

    public func getValidToken(accountID: AccountID) async throws -> ValidAccessToken {
        let envelope = try readEnvelope(accountID: accountID)
        if now() < envelope.refreshDeadline {
            return envelope.token
        }
        return try await refresh(accountID: accountID, mode: .proactive)
    }

    public func refreshAfterUnauthorized(
        accountID: AccountID,
        rejectedRevision: CredentialRevision
    ) async throws -> ValidAccessToken {
        let envelope = try readEnvelope(accountID: accountID)
        if envelope.revision != rejectedRevision {
            return envelope.token
        }
        return try await refresh(
            accountID: accountID,
            mode: .forced(rejectedRevision: rejectedRevision)
        )
    }

    // MARK: - One item, read and written

    /// The name of the account's item. An id that names none has no sign-in here and cannot get one, which is what
    /// `.credentialUnavailable` says: a poll stops asking for the account, a sign-in fails before the browser opens, and a
    /// removal deletes nothing and does not say that it did. Every item in the store stays as it is.
    func reference(for accountID: AccountID) throws -> CredentialReference {
        guard let reference = CredentialReference(accountID: accountID) else {
            emit(
                operation: .keychainRead,
                outcome: .contractViolation,
                accountID: accountID,
                provider: nil,
                code: "credential.reference.refused"
            )
            throw TokenVaultError.credentialUnavailable
        }
        return reference
    }

    func readEnvelope(accountID: AccountID) throws -> StoredTokenEnvelope {
        let reference = try reference(for: accountID)
        guard let data = try readData(reference, accountID: accountID) else {
            throw TokenVaultError.credentialUnavailable
        }
        do {
            return try StoredTokenCoder.decode(data)
        } catch {
            emit(
                operation: .keychainRead,
                outcome: .permanent,
                accountID: accountID,
                provider: nil,
                code: "credential.envelope.corrupt"
            )
            throw TokenVaultError.credentialCorrupt
        }
    }

    func readData(
        _ reference: CredentialReference,
        accountID: AccountID
    ) throws -> Data? {
        do {
            let data = try itemStore.read(reference)
            emit(
                operation: .keychainRead,
                outcome: .ok,
                accountID: accountID,
                provider: nil,
                code: data == nil ? "keychain.read.absent" : "keychain.read.ok"
            )
            return data
        } catch {
            throw storageError(
                error,
                operation: .keychainRead,
                accountID: accountID,
                code: "keychain.read.failed"
            )
        }
    }

    func writeData(
        _ data: Data,
        reference: CredentialReference,
        accountID: AccountID
    ) throws {
        do {
            try itemStore.upsert(data, for: reference)
            emit(
                operation: .keychainWrite,
                outcome: .ok,
                accountID: accountID,
                provider: nil,
                code: "keychain.write.ok"
            )
        } catch {
            throw storageError(
                error,
                operation: .keychainWrite,
                accountID: accountID,
                code: "keychain.write.failed"
            )
        }
    }

    func storageError(
        _ error: any Error,
        operation: DiagOperation,
        accountID: AccountID?,
        code: StaticString
    ) -> TokenVaultError {
        let diagnosticCode: StaticString
        if let keychainError = error as? KeychainError {
            switch keychainError {
            case .unavailable:
                diagnosticCode = "keychain.unavailable"
            case .unexpected:
                diagnosticCode = "keychain.unexpected"
            case .malformedResult:
                diagnosticCode = "keychain.malformed-result"
            }
        } else {
            diagnosticCode = code
        }
        emit(
            operation: operation,
            outcome: .transient,
            accountID: accountID,
            provider: nil,
            code: diagnosticCode
        )
        return .storageTemporarilyUnavailable
    }

    // MARK: - The account's generation, and the log

    /// Advanced by every removal, so a flight or a store that began before it can tell it lost.
    func generation(for accountID: AccountID) -> UInt64 {
        lifecycleGeneration[accountID, default: 0]
    }

    func emit(
        operation: DiagOperation,
        outcome: DiagOutcome,
        accountID: AccountID?,
        provider: Provider?,
        code: StaticString,
        revision: CredentialRevision? = nil,
        httpStatus: Int? = nil,
        bodyByteCount: Int? = nil,
        lineage: DiagLineage? = nil,
        refusal: OAuthRefusal? = nil
    ) {
        log?.emit(
            DiagEvent(
                provider: provider,
                operation: operation,
                outcome: outcome,
                httpStatus: httpStatus,
                sizeBucket: bodyByteCount.map(diagnosticSizeBucket),
                machineErrorCode: code,
                revision: revision,
                accountHash: accountID.map(redactedAccountHash),
                lineage: lineage,
                refusal: refusal
            )
        )
    }
}

extension QotaFolioTokenVault: OwnedGrantEnding {}
