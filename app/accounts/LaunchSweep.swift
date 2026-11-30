import Foundation
import QotaFolioCore

/// The launch's sweep of the Keychain, once the accounts are read: `run` takes the accounts the
/// catalog loaded and the items the vault finds, and repairs the Keychain only where this launch
/// could read both. The app's launch and the stage's test run this one code.
public nonisolated enum LaunchSweep {
    /// The sweep on the catalog, which `load()` has read, and the vault: the sign-ins it reconnected,
    /// by account, for the launch to settle and hand to the polling.
    @MainActor
    public static func run(catalog: any AccountCataloging, vault: any TokenVaultMaintenance) async -> [AccountID: CredentialRevision] {
        let records = records(from: catalog.accounts)
        return await apply(catalog: catalog, vault: vault, records: records, scan: await vault.scanStoredCredentials())
    }

    static func records(
        from accounts: [AccountConfig]
    ) -> [CredentialReconcileRecord] {
        accounts.map { account in
            let failedRevision: CredentialRevision? = if case .needsReauthentication(let revision) = account.authorizationState {
                revision
            } else {
                nil
            }
            return CredentialReconcileRecord(
                reference: account.credentialReference,
                accountID: account.id,
                provider: account.provider,
                failedRevision: failedRevision
            )
        }
    }

    /// Startup credential reconciliation, and the one rule that makes it safe to run: this launch
    /// may repair the credential store only if this launch could read it.
    ///
    /// `scanStoredCredentials()` returns an enum, not a set, so that "the store could not be
    /// enumerated" is never mistaken for "nothing is unreferenced". The gate below is the first
    /// half of that rule and it belongs here, before any repair: `.unavailable` calls no `reconcile(_:)`
    /// at all, so this launch deletes nothing and writes no authorization state derived from a
    /// store it never read. `reconcile`'s own availability abort cannot stand in for this gate,
    /// because a second enumeration can succeed after the sweep's scan failed — and a deletion
    /// decided by that second read would be exactly the conflation the enum exists to forbid.
    ///
    /// The second half is the outcome, and `reconcile(_:)` states it. A bare map cannot: its
    /// emptiness means both "I finished and there was nothing to repair" and "I stopped because
    /// the store would not answer", and the difference cannot be re-derived by enumerating the
    /// store again — a pass that aborts on a READ while enumeration still works and leaves no
    /// orphan behind looks exactly like a clean pass, the locked-Keychain-with-a-tidy-store case,
    /// in which the user would be told everything was fine while nothing had been checked.
    /// `CredentialReconcileOutcome` carries the verdict, so the switch below reads the fact
    /// instead of deriving it, and a consumer that forgets an abort does not compile. The advisory
    /// is published only AFTER the pass, and never before: silence is the one disposition that is
    /// definitely wrong here.
    @MainActor static func apply(
        catalog: any AccountCataloging,
        vault: any TokenVaultMaintenance,
        records: [CredentialReconcileRecord],
        scan: StoredCredentialScan
    ) async -> [AccountID: CredentialRevision] {
        switch (catalog.loadState, scan) {
        case (.missing, .unavailable),
             (.unreadable, .unavailable),
             (.loaded, .unavailable):
            catalog.setRecoveryAdvisory(.credentialStoreUnreachable)
            return [:]

        case (.missing, .enumerated(let stored)),
             (.unreadable, .enumerated(let stored)):
            let referenced = Set(records.map(\.reference))
            let unreferenced = stored.subtracting(referenced)
            catalog.setRecoveryAdvisory(
                unreferenced.isEmpty
                    ? nil
                    : .credentialsWithoutCatalog(count: unreferenced.count)
            )
            return [:]

        case (.loaded, .enumerated):
            switch await vault.reconcile(records) {
            case .completed(let reauthenticated):
                catalog.setRecoveryAdvisory(nil)
                return reauthenticated

            // The three refusals are listed rather than matched with `_` so that a fourth one
            // cannot be added without someone deciding here what the user is told about it. All
            // three say the same true thing today: this launch could not finish checking the
            // credential store, so nothing about those credentials may be reported as settled.
            case .aborted(.enumerationRefused, let reauthenticated),
                 .aborted(.itemReadRefused, let reauthenticated),
                 .aborted(.itemDeleteRefused, let reauthenticated):
                catalog.setRecoveryAdvisory(.credentialStoreUnreachable)
                return reauthenticated
            }

        case (.loading, _):
            assertionFailure("AccountCatalog remained loading after load().")
            catalog.setRecoveryAdvisory(.credentialStoreUnreachable)
            return [:]
        }
    }
}
