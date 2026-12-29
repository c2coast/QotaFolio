import Foundation
import Kit
import Observation
import QotaFolioCore
import Store

/// The accounts every part of the app reads, kept in the store.
///
/// **The load state is the store's answer**, read once at launch, after the store opened and the
/// migration from 1.0.0 ended and before the sweep of the Keychain: `StoredAccounts` says it. Only
/// `.loaded` lets the sweep delete a sign-in. `.unreadable` takes no change for the rest of the
/// session, and holds no account when the store could not say which there are: the panel says the
/// list cannot be read, and the next launch reads again.
///
/// **A change applies to `accounts` at once**, so the panel never waits on the disk, and is then
/// written whole to the store, on the store's own queue, in the order the changes were made. Changes
/// that arrive while a write waits to start share it. An SQLite write commits or throws, and one that
/// throws leaves the store as it was. So a failed write puts memory back to what the store holds and
/// makes the catalog unreadable: what the person sees is what is kept, and the panel says why nothing
/// more can change until the app is opened again.
///
/// The rules of the list are kept here: `qotaFolioMaximumAccounts` at most, counting the adds under way; the order
/// renumbered from 0; a name trimmed and never empty; a reorder an exact permutation; and a change
/// that changes nothing writes nothing.
@MainActor @Observable
public final class AccountCatalog: AccountCataloging, AccountAuthorizationStateSink {
    public private(set) var accounts: [AccountConfig] = []
    public private(set) var pendingReservationCount = 0
    public private(set) var loadState: CatalogLoadState = .loading
    public private(set) var recoveryAdvisory: CatalogRecoveryAdvisory?

    /// Nil when the store did not open. The catalog is then unreadable.
    @ObservationIgnored private let recorder: Recorder?
    @ObservationIgnored private let log: (any RedactingLog)?
    @ObservationIgnored private var reservations: [QotaFolioModel.AccountID: Reservation] = [:]
    @ObservationIgnored private var lineage: [QotaFolioModel.AccountID: CredentialRevision] = [:]
    /// The provider's words on why it refused the refresh that ended an account's sign-in, for the Health list. Kept
    /// in memory only, as the vault handed them: the store holds that the account needs sign-in, and a launch
    /// after the refusal knows that without the words.
    @ObservationIgnored private var reasons: [QotaFolioModel.AccountID: String] = [:]

    /// What the store holds: the accounts as of the last write that committed, or as read.
    @ObservationIgnored private var kept = Snapshot(accounts: [], lineage: [:])
    /// The tail of the chain of writes. `drainPendingCommits` awaits it.
    @ObservationIgnored private var writes: Task<Void, Never>?
    /// True while a write is scheduled and has not yet taken the list it writes.
    @ObservationIgnored private var hasQueuedWrite = false
    /// One entry per change folded into the next write, so the diagnostics stay one event per change.
    @ObservationIgnored private var pendingAttribution: [QotaFolioModel.AccountID?] = []

    public init(recorder: Recorder?, log: (any RedactingLog)? = nil) {
        self.recorder = recorder
        self.log = log
    }

    /// Reads the store's accounts, once. Call it after the migration and before the sweep.
    public func load() async {
        guard loadState == .loading else { return }
        let stored: StoredAccounts
        if let recorder {
            do {
                stored = StoredAccounts(try await recorder.accounts())
            } catch {
                stored = .unreadable("the store did not read its accounts: \(error)")
            }
        } else {
            stored = .unreadable("the store did not open")
        }
        switch stored {
        case .missing:
            loadState = .missing
            emitLoad(.ok, "catalog.missing")
        case .loaded(let configs):
            accounts = Self.normalized(configs)
            loadState = .loaded
            emitLoad(.ok, "catalog.loaded")
        case .unreadable:
            loadState = .unreadable
            emitLoad(.permanent, "catalog.unreadable")
        }
        kept = snapshot()
    }

    /// True when a change may be kept: the store answered, and every write since has committed.
    private var takesChanges: Bool { loadState == .missing || loadState == .loaded }

    public func setRecoveryAdvisory(_ advisory: CatalogRecoveryAdvisory?) {
        recoveryAdvisory = advisory
    }

    public func reserveAddSlot(name: String, provider: AccountProvider) throws -> QotaFolioModel.AccountID {
        guard takesChanges else { throw AccountCatalogError.catalogUnreadable }
        guard accounts.count + pendingReservationCount < qotaFolioMaximumAccounts else {
            throw AccountCatalogError.accountLimitReached(maximum: qotaFolioMaximumAccounts)
        }
        let id = QotaFolioModel.AccountID(rawValue: UUID())
        reservations[id] = Reservation(name: name.trimmingCharacters(in: .whitespacesAndNewlines), provider: provider)
        pendingReservationCount = reservations.count
        return id
    }

    /// Throws for the catalog that is already unreadable. A write that fails afterwards takes the row
    /// back out and makes the catalog unreadable, which the panel says.
    public func finalizeAdd(_ pendingID: QotaFolioModel.AccountID, revision: CredentialRevision) throws {
        guard takesChanges else { throw AccountCatalogError.catalogUnreadable }
        guard let reservation = reservations.removeValue(forKey: pendingID) else { return }
        pendingReservationCount = reservations.count
        accounts.append(AccountConfig(
            id: pendingID, name: reservation.name, provider: reservation.provider,
            credentialReference: CredentialReference(accountID: pendingID), displayOrder: accounts.count,
            authorizationState: .connected))
        accounts = Self.normalized(accounts)
        lineage[pendingID] = revision
        scheduleWrite(attributedTo: pendingID)
    }

    public func releaseReservation(_ pendingID: QotaFolioModel.AccountID) {
        guard reservations.removeValue(forKey: pendingID) != nil else { return }
        pendingReservationCount = reservations.count
    }

    public func remove(_ id: QotaFolioModel.AccountID) {
        guard takesChanges, accounts.contains(where: { $0.id == id }) else { return }
        accounts = Self.normalized(accounts.filter { $0.id != id })
        lineage[id] = nil
        reasons[id] = nil
        scheduleWrite(attributedTo: id)
    }

    public func rename(_ id: QotaFolioModel.AccountID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard takesChanges, !trimmed.isEmpty,
              let index = accounts.firstIndex(where: { $0.id == id }), accounts[index].name != trimmed else { return }
        accounts[index].name = trimmed
        scheduleWrite(attributedTo: id)
    }

    public func reorder(_ orderedIDs: [QotaFolioModel.AccountID]) {
        guard takesChanges, orderedIDs.count == accounts.count, Set(orderedIDs) == Set(accounts.map(\.id)) else { return }
        let byID = Dictionary(uniqueKeysWithValues: accounts.map { ($0.id, $0) })
        let reordered = orderedIDs.enumerated().map { offset, id in
            var account = byID[id]!
            account.displayOrder = offset
            return account
        }
        guard reordered != accounts else { return }
        accounts = reordered
        scheduleWrite(attributedTo: nil)
    }

    /// Records which provider account a row's grant belongs to, and whether that is in doubt, as the
    /// reconnect rule decided. A row that already carries both is left alone, and nothing is written.
    public func recordProviderIdentity(_ identity: ProviderAccountIdentity?, inDoubt: Bool, for id: QotaFolioModel.AccountID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }),
              accounts[index].providerIdentity != identity || accounts[index].identityInDoubt != inDoubt else { return }
        accounts[index].providerIdentity = identity
        accounts[index].identityInDoubt = inDoubt
        if takesChanges { scheduleWrite(attributedTo: id) }
    }

    /// The vault's word on a sign-in applies to memory even in an unreadable catalog, whose rows the
    /// panel does not show, so the polling stops asking with a sign-in that was refused. It is written
    /// only when the catalog takes changes.
    public func markConnected(_ id: QotaFolioModel.AccountID, revision: CredentialRevision) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].authorizationState = .connected
        lineage[id] = revision
        reasons[id] = nil
        if takesChanges { scheduleWrite(attributedTo: id) }
    }

    /// A refusal of an older sign-in than the one the row holds now is not this row's news, and is
    /// dropped.
    public func markNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?) {
        markNeedsReauthentication(id, failedRevision: failedRevision, reason: nil)
    }

    private func markNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?, reason: String?) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        if let failedRevision, let current = lineage[id], current != failedRevision { return }
        accounts[index].authorizationState = .needsReauthentication(failedRevision: failedRevision)
        reasons[id] = reason
        if takesChanges { scheduleWrite(attributedTo: id) }
    }

    /// The provider's words on why the sign-in of an account that needs it again ended, when this launch heard them.
    public func reason(of id: QotaFolioModel.AccountID) -> String? {
        reasons[id]
    }

    // MARK: - AccountAuthorizationStateSink

    /// The vault's report. Awaiting it awaits the write, so a refresh flight stays alive until the
    /// account it changed is kept, inside the drain that quit and Uninstall already await.
    public func recordConnected(_ id: QotaFolioModel.AccountID, revision: CredentialRevision) async {
        markConnected(id, revision: revision)
        await drainPendingCommits()
    }

    public func recordNeedsReauthentication(_ id: QotaFolioModel.AccountID, failedRevision: CredentialRevision?, refusal: OAuthRefusal?) async {
        markNeedsReauthentication(id, failedRevision: failedRevision, reason: refusal?.reason)
        await drainPendingCommits()
    }

    /// Waits for every write scheduled before the call, and for none scheduled after it. A write is
    /// never abandoned when the caller is cancelled.
    public func drainPendingCommits() async {
        await writes?.value
    }

    // MARK: - The writes

    private func scheduleWrite(attributedTo id: QotaFolioModel.AccountID?) {
        pendingAttribution.append(id)
        guard !hasQueuedWrite else { return }
        hasQueuedWrite = true
        let previous = writes
        // `self` is held on purpose: a write under way outlives every other reference to the catalog.
        writes = Task { [self] in
            await previous?.value
            await writeNext()
        }
    }

    /// Writes the list as it stands now. Nothing suspends between taking the list and the write, so
    /// every change made after it schedules its own write behind this one.
    private func writeNext() async {
        hasQueuedWrite = false
        let attribution = pendingAttribution
        pendingAttribution = []
        guard takesChanges, let recorder else {
            // An earlier write failed. This list was made on top of a change the store does not hold.
            for id in attribution { emitPersist(.refused, "catalog.commit_abandoned", id) }
            return
        }
        let pending = snapshot()
        do {
            try await recorder.setAccounts(pending.accounts.map { Kit.Account($0) })
            if loadState == .missing { loadState = .loaded }
            kept = pending
            for id in attribution { emitPersist(.ok, "catalog.persisted", id) }
        } catch {
            accounts = kept.accounts
            lineage = kept.lineage
            loadState = .unreadable
            for id in attribution { emitPersist(.transient, "catalog.write", id) }
        }
    }

    private func snapshot() -> Snapshot {
        Snapshot(accounts: accounts, lineage: lineage)
    }

    /// Ordered by place, then by id, and renumbered from 0.
    static func normalized(_ source: [AccountConfig]) -> [AccountConfig] {
        source
            .sorted { ($0.displayOrder, $0.id.rawValue.uuidString) < ($1.displayOrder, $1.id.rawValue.uuidString) }
            .enumerated()
            .map { offset, value in
                var account = value
                account.displayOrder = offset
                return account
            }
    }

    private func emitLoad(_ outcome: DiagOutcome, _ code: StaticString) {
        log?.emit(DiagEvent(provider: nil, operation: .catalogLoad, outcome: outcome, machineErrorCode: code))
    }

    private func emitPersist(_ outcome: DiagOutcome, _ code: StaticString, _ id: QotaFolioModel.AccountID?) {
        log?.emit(DiagEvent(provider: nil, operation: .catalogPersist, outcome: outcome, machineErrorCode: code,
                            accountHash: id.map(redactedAccountHash)))
    }

    private struct Reservation {
        let name: String
        let provider: AccountProvider
    }

    /// Exactly what a write keeps: the rows and the lineage of their sign-ins. Not the load state, the
    /// advisory or the reservations, none of which is in the store.
    private struct Snapshot {
        let accounts: [AccountConfig]
        let lineage: [QotaFolioModel.AccountID: CredentialRevision]
    }
}
