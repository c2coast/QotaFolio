import Foundation
import Kit
import QotaFolioModel

/// What one referenced account's item said when the sweep read it.
nonisolated enum CredentialProbe: Equatable, Sendable {
    case present(revision: CredentialRevision, provider: AccountProvider)
    case absent
    case unreadable
}

nonisolated enum ReconcileAction: Equatable, Sendable {
    case deleteOrphan(CredentialReference)
    case markConnected(AccountID, revision: CredentialRevision)
    case markNeedsReauthentication(AccountID, failedRevision: CredentialRevision?)
}

/// The sweep's decision, from what it read and nothing else.
///
/// An item no account names is an orphan, and goes. An account whose item is missing, or holds
/// another provider's grant, needs a new sign-in. An account marked as needing one whose item
/// now holds another revision is connected again: a sign-in that landed and was not recorded. An
/// item that cannot be read is left alone, because unreadable is not absent.
nonisolated enum CredentialReconciler {
    static func decide(
        records: [CredentialReconcileRecord],
        stored: Set<CredentialReference>,
        probes: [AccountID: CredentialProbe]
    ) -> [ReconcileAction] {
        let referenced = Set(records.map(\.reference))
        let orphanActions = stored
            .subtracting(referenced)
            .sorted { $0.rawValue < $1.rawValue }
            .map(ReconcileAction.deleteOrphan)

        var actions = orphanActions
        actions.reserveCapacity(orphanActions.count + records.count)

        for record in records {
            guard let probe = probes[record.accountID] else {
                assertionFailure("Credential reconciliation is missing a gathered probe.")
                continue
            }

            switch probe {
            case .present(let revision, let provider):
                if provider != record.provider {
                    actions.append(
                        .markNeedsReauthentication(record.accountID, failedRevision: nil)
                    )
                } else if let failedRevision = record.failedRevision,
                          failedRevision != revision {
                    actions.append(.markConnected(record.accountID, revision: revision))
                }
            case .absent:
                actions.append(
                    .markNeedsReauthentication(record.accountID, failedRevision: nil)
                )
            case .unreadable:
                break
            }
        }

        return actions
    }
}

extension QotaFolioTokenVault {
    /// Which sign-ins the Keychain holds: references, never secrets, and nothing is changed.
    ///
    /// The answer is an enum and not an optional set, because `?? []` would turn "the Keychain did not answer" into "it
    /// holds nothing". On the first, `LaunchSweep` repairs nothing and says that the sign-ins could not be checked.
    public func scanStoredCredentials() async -> StoredCredentialScan {
        do {
            let references = try itemStore.enumerateReferences()
            emit(
                operation: .reconcile,
                outcome: .ok,
                accountID: nil,
                provider: nil,
                code: "keychain.scan.ok"
            )
            return .enumerated(references)
        } catch {
            emit(
                operation: .reconcile,
                outcome: .transient,
                accountID: nil,
                provider: nil,
                code: "keychain.scan.unavailable"
            )
            return .unavailable
        }
    }

    /// One reconciliation pass, and the one thing it must never do: report an abort as a clean pass.
    ///
    /// The return type is `CredentialReconcileOutcome` and not a map because an empty map says both
    /// "I finished and there was nothing to repair" and "I stopped because the store would not
    /// answer" — the collapse `StoredCredentialScan` is an enum to forbid, one level up. Each of the
    /// three exits below names the refusal it saw, so no pass can claim to have stopped without
    /// saying what stopped it, and no caller can read a stopped pass as a finished one.
    ///
    /// FAIL-CLOSED: both READ refusals return before a single action is computed, so no
    /// deletion and no `.markNeedsReauthentication` can ever rest on a partial read.
    public func reconcile(
        _ records: [CredentialReconcileRecord]
    ) async -> CredentialReconcileOutcome {
        let stored: Set<CredentialReference>
        do {
            stored = try itemStore.enumerateReferences()
        } catch {
            emit(
                operation: .reconcile,
                outcome: .transient,
                accountID: nil,
                provider: nil,
                code: "reconcile.enumeration.failed"
            )
            return .aborted(.enumerationRefused, reauthenticated: [:])
        }

        var probes = [AccountID: CredentialProbe]()
        probes.reserveCapacity(records.count)
        for record in records {
            do {
                guard let data = try itemStore.read(record.reference) else {
                    probes[record.accountID] = .absent
                    continue
                }
                do {
                    let envelope = try StoredTokenCoder.decode(data)
                    probes[record.accountID] = .present(
                        revision: envelope.revision,
                        provider: envelope.provider
                    )
                } catch {
                    probes[record.accountID] = .unreadable
                }
            } catch {
                emit(
                    operation: .reconcile,
                    outcome: .transient,
                    accountID: record.accountID,
                    provider: record.provider,
                    code: "reconcile.probe.failed"
                )
                return .aborted(.itemReadRefused, reauthenticated: [:])
            }
        }

        let actions = CredentialReconciler.decide(
            records: records,
            stored: stored,
            probes: probes
        )

        var repaired = [AccountID: CredentialRevision]()
        for action in actions {
            switch action {
            case .deleteOrphan(let reference):
                do {
                    // Local only, and deliberately: an orphan has no account row left to name,
                    // this runs at launch, and a launch does not owe the network a request.
                    try itemStore.delete(reference)
                } catch {
                    emit(
                        operation: .reconcile,
                        outcome: .transient,
                        accountID: nil,
                        provider: nil,
                        code: "reconcile.delete.failed"
                    )
                    // The reads all answered and the sweep did not finish. `repaired` is carried out
                    // rather than dropped: an abort rolls nothing back, and every revision in it is
                    // already durably committed to the catalog.
                    return .aborted(.itemDeleteRefused, reauthenticated: repaired)
                }
            case .markConnected(let id, let revision):
                // Awaiting the report means awaiting its durable commit, so a revision
                // only enters `repaired` once the catalog change for it is on the device.
                await sink.recordConnected(id, revision: revision)
                repaired[id] = revision
            case .markNeedsReauthentication(let id, let failedRevision):
                await sink.recordNeedsReauthentication(id, failedRevision: failedRevision, refusal: nil)
            }
        }

        emit(
            operation: .reconcile,
            outcome: .ok,
            accountID: nil,
            provider: nil,
            code: "reconcile.completed"
        )
        return .completed(reauthenticated: repaired)
    }
}
