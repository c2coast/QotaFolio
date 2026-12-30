import Foundation
import Kit

/// Ending every grant this app holds, for the one caller that means all of them.
///
/// "Uninstall QotaFolio…" needs this and nothing else the vault can do, so this is what it is handed.
/// The vault is where it lives because the vault is the only thing that holds a refresh token,
/// and a refresh token has no business leaving it — not even to be revoked.
public nonisolated protocol OwnedGrantEnding: Sendable {
    func endEveryGrant() async -> OwnedGrantRemoval
}

/// What a whole-app removal did on this Mac, and what it left running on the network.
///
/// Two facts, and they are deliberately not one. The local deletion either happened or it did
/// not, and the user is told which. The revokes have no outcome anyone can honestly report —
/// RFC 7009 has the server answer 200 both for a token it revoked and for one it never issued —
/// so there is nothing to branch on, only something a caller may give a bounded moment before
/// the process ends.
///
/// Folding the two together would make a deadline that expired look exactly like a wipe that
/// failed, and telling a user their sign-ins are still on this Mac when they are not — or worse,
/// the reverse — is the one thing this removal must never get wrong.
public nonisolated struct OwnedGrantRemoval: Sendable {
    /// True when every credential this app owns is gone from this Mac.
    public let credentialsDeleted: Bool

    private let revocations: Task<Void, Never>

    init(credentialsDeleted: Bool, revocations: Task<Void, Never>) {
        self.credentialsDeleted = credentialsDeleted
        self.revocations = revocations
    }

    /// Waits for the revokes this removal started. Optional, and the caller owns the deadline.
    ///
    /// There is deliberately no way to cancel them from here. Cancelling is the one thing a
    /// caller could do that would make the app worse at the job the user has just asked for, and
    /// a caller that has waited long enough already has what it needs: it stops waiting, and
    /// leaves them running for as long as the process lives.
    public func awaitRevocations() async { await revocations.value }
}

/// One grant, read out of the store before anything was deleted, with the client that can end it.
private nonisolated struct PendingRevocation: Sendable {
    let revoker: any GrantRevoking
    let refreshToken: SecretString
}

extension QotaFolioTokenVault {
    /// Deletes one account's sign-in from this Mac, and then, with `endsGrant`, ends its grant at the provider.
    ///
    /// The order is deliberate, and it is the reverse of the one a provider's own client may use.
    /// Deleting first means no network failure, no cancellation and no quit can leave a
    /// credential on the user's Mac after they asked for it to go, which is the harm this path
    /// exists to prevent. Revoking afterwards, with the secret already in hand, costs nothing and
    /// ends the grant at the provider as well; a revoke that never lands leaves a live token on a
    /// settings page the user can clear themselves.
    ///
    /// The app revokes only a grant it minted. Every credential here came from QotaFolio's own
    /// sign-in flow and lives in QotaFolio's own Keychain item, and the app reads no other
    /// application's credential store.
    ///
    /// `endEveryGrant()` is this for the whole app, and the two must never disagree about what
    /// ending a grant means.
    ///
    /// `endsGrant` is false when the grant may be one of an account that the list holds, for an account that a person removes
    /// and for a new one that the list could not take: the sign-in then goes from this Mac alone. The caller knows the list,
    /// so the rule is the caller's: `ProviderIdentityEnrollment.mayBeListed`.
    public func deleteTokens(for accountID: AccountID, endsGrant: Bool = true) async throws {
        let reference = try reference(for: accountID)
        lifecycleGeneration[accountID] = generation(for: accountID) &+ 1
        if let flight = inFlightRefresh.removeValue(forKey: accountID) {
            flight.task.cancel()
        }

        // Read before the delete, because after it there is nothing left to revoke with. A
        // credential that is missing or unreadable simply has no grant this app can end.
        let grant = try? readEnvelope(accountID: accountID)

        var deletionFailure: TokenVaultError?
        do {
            try itemStore.delete(reference)
            emit(
                operation: .keychainWrite,
                outcome: .ok,
                accountID: accountID,
                provider: nil,
                code: "keychain.delete.ok"
            )
        } catch {
            deletionFailure = storageError(
                error,
                operation: .keychainWrite,
                accountID: accountID,
                code: "keychain.delete.failed"
            )
        }

        if endsGrant, let grant, let revoker = revokers[grant.provider] {
            await revoker.revoke(refreshToken: grant.refreshToken)
        }

        if let deletionFailure { throw deletionFailure }
    }

    /// Ends every grant this app holds — on this Mac first, then at each provider that issued one.
    ///
    /// This is `deleteTokens(for:)` for the whole app, and it is what "Uninstall QotaFolio…" is wired
    /// to: the button that means "I am done with this app entirely" ends every grant, because no account
    /// stays that one of them could belong to.
    ///
    /// **Read, then delete, then talk to the network — in that order and no other.** After the
    /// Keychain items are gone there is no refresh token left to revoke with, so the envelopes
    /// are read first. And the deletion never waits for a byte of network: this call returns as
    /// soon as the local half is finished, with the revokes it started still running behind the
    /// handle it hands back. That is the same order Disconnect follows and it matters more here,
    /// because a user who has asked to be gone will not look again.
    ///
    /// **The deletion does not depend on the reading.** Any of those reads can fail — a locked
    /// keychain, an envelope from a schema this build does not know, an item written by a
    /// version that no longer exists — and none of it can leave a credential behind, because the
    /// wipe is a single whole-service delete that names no item at all. A credential this app
    /// cannot read is still deleted. It simply cannot be revoked, and that is the honest trade:
    /// nothing this app can only half-understand becomes a reason to leave it on the user's Mac.
    ///
    /// **Only grants this app minted.** Every credential here came from QotaFolio's own sign-in
    /// flow and lives in QotaFolio's own Keychain service, derived from this bundle's own
    /// identifier — so a Debug build cannot reach the installed app's items, and neither build
    /// can reach another application's. The app reads no other credential store, so there is
    /// nothing else within reach. The rule is "never revoke a credential we did not mint", not
    /// "never revoke".
    ///
    /// A provider whose folder names no revoke address simply has no entry in `revokers`. Its
    /// credential is deleted and that is all. The dictionary says so, and no branch anywhere has
    /// to ask which provider this is.
    public func endEveryGrant() async -> OwnedGrantRemoval {
        // Nothing may commit a credential on top of the wipe. A refresh whose POST is still in
        // the air re-reads the item before it writes and finds it gone, so a resurrection is
        // already impossible -- this closes it one step earlier and stops a request nobody will
        // ever read. A store attempt is invalidated the same way `deleteTokens(for:)` does it.
        for (accountID, flight) in inFlightRefresh {
            lifecycleGeneration[accountID] = generation(for: accountID) &+ 1
            flight.task.cancel()
        }
        inFlightRefresh.removeAll()
        for accountID in activeStore.keys {
            lifecycleGeneration[accountID] = generation(for: accountID) &+ 1
        }

        let pending = readEveryRevocableGrant()

        var credentialsDeleted = true
        do {
            try itemStore.deleteAllOwnedItems()
            emit(
                operation: .keychainWrite,
                outcome: .ok,
                accountID: nil,
                provider: nil,
                code: "keychain.delete.all.ok"
            )
        } catch {
            credentialsDeleted = false
            _ = storageError(
                error,
                operation: .keychainWrite,
                accountID: nil,
                code: "keychain.delete.all.failed"
            )
        }

        // The revokes run even when the delete refused, and that is deliberate. The user asked to
        // be done with this app. A credential still sitting on their Mac is better dead than
        // alive, and they are told separately that the deletion did not finish.
        //
        // `@concurrent` and not the vault's own executor: these calls need no vault state, and a
        // revoke that stalls must not hold the actor while the rest of the removal runs.
        let revocations = Task { @concurrent in
            await withTaskGroup(of: Void.self) { group in
                for grant in pending {
                    group.addTask { await grant.revoker.revoke(refreshToken: grant.refreshToken) }
                }
            }
        }

        return OwnedGrantRemoval(
            credentialsDeleted: credentialsDeleted,
            revocations: revocations
        )
    }

    /// Every grant this app holds that some provider can be told about, read before anything goes.
    ///
    /// Best effort, item by item, and unable to fail as a whole on purpose. An enumeration that
    /// refuses yields nothing to revoke and changes nothing about the wipe that follows it. A
    /// single item that will not read or decode costs its own revoke and no other.
    ///
    /// One `SecItemCopyMatching` cannot do this: asking for the data of every item at once is
    /// `errSecParam` on this app's keychain. See `KeychainTokenStore.enumerateReferences()`.
    private func readEveryRevocableGrant() -> [PendingRevocation] {
        guard !revokers.isEmpty else { return [] }

        let references: Set<CredentialReference>
        do {
            references = try itemStore.enumerateReferences()
        } catch {
            emit(
                operation: .reconcile,
                outcome: .transient,
                accountID: nil,
                provider: nil,
                code: "keychain.scan.unavailable"
            )
            return []
        }

        var pending: [PendingRevocation] = []
        pending.reserveCapacity(references.count)
        for reference in references {
            guard let data = try? itemStore.read(reference),
                  let envelope = try? StoredTokenCoder.decode(data) else {
                // The credential still goes; only its grant survives, and nothing else in this
                // removal changes. Recorded because every other read in this vault is recorded,
                // and because a user whose grant stayed live deserves the reason to exist
                // somewhere -- an entirely silent path would make it unfindable.
                emit(
                    operation: .keychainRead,
                    outcome: .permanent,
                    accountID: nil,
                    provider: nil,
                    code: "revoke.credential.unreadable"
                )
                continue
            }
            // A provider with no revoker is not a failure and not a branch. Its folder names no
            // revoke address, so it has no entry, and the dictionary says so.
            guard let revoker = revokers[envelope.provider] else { continue }
            pending.append(
                PendingRevocation(revoker: revoker, refreshToken: envelope.refreshToken)
            )
        }
        return pending
    }
}
