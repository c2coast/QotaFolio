import Observation

// The vault's reporting seam, and ONLY the vault's. Both members are `async` because a report
// is not finished until the catalog change it describes is durable on the device. The vault awaits
// them, so a refresh flight stays in `inFlightRefresh` until its commit lands — which is what makes
// the vault's quiescence drain, the one quit and uninstall await, cover the commit
// too. No separate shutdown hook is needed for the automatic path.
//
// `AccountCataloging` does not inherit this protocol.
// The UI-facing `markConnected` is a synchronous optimistic mutation and must stay synchronous for its
// MainActor callers; the vault's report must be async. One type implements both, so they cannot share a
// name — a sync/async overload pair differing only in `async` is an overload-resolution trap. Hence
// `record…` here and `mark…` on `AccountCataloging`.
@MainActor public protocol AccountAuthorizationStateSink: AnyObject, Sendable {
  func recordConnected(_ id: AccountID, revision: CredentialRevision) async
  // `refusal` is the provider's refusal of the refresh that ended the sign-in, with every part of the token withheld,
  // or nil when no refusal ended it, as at the launch's sweep.
  func recordNeedsReauthentication(_ id: AccountID, failedRevision: CredentialRevision?, refusal: OAuthRefusal?) async }

@MainActor public protocol AccountCataloging: AnyObject, Sendable, Observable {
  var accounts: [AccountConfig] { get }             // ordered by displayOrder. Pending-add reservations do NOT appear here
  var pendingReservationCount: Int { get }          // reservations count toward the ≤5 cap and the "N of 5" header via THIS, so no ghost row renders mid-add and the strip never sees a snapshot-less account
  // What the store said of the accounts at launch, and whether every write since has committed:
  // `.missing` (it never held an account), `.loaded`, or `.unreadable` (it could not say, or a write
  // failed). Only `.loaded` lets the startup sweep delete a sign-in. `.unreadable` holds for the rest
  // of the session: nothing in it can be cleared by reading again, and the next launch reads afresh.
  var loadState: CatalogLoadState { get }
  var recoveryAdvisory: CatalogRecoveryAdvisory? { get }   // see CatalogRecoveryAdvisory below
  func setRecoveryAdvisory(_ advisory: CatalogRecoveryAdvisory?)   // composition root ONLY, after the startup vault-enumeration check
  // ADD is two-phase: reserve (counts toward the ≤5 cap) → coordinator runs performStore → finalize or release.
  func reserveAddSlot(name: String, provider: AccountProvider) throws -> AccountID   // throws AccountCatalogError
  func finalizeAdd(_ pendingID: AccountID, revision: CredentialRevision) throws      // durable finalization throws .catalogUnreadable
  func releaseReservation(_ pendingID: AccountID)   // synchronous, nonthrowing, idempotent cleanup; NOT `remove` (which is for real rows)
  // Only `releaseReservation` is nonthrowing; reserveAddSlot and finalizeAdd remain throwing.
  // Release is legal in every load state and touches ONLY memory-resident reservation bookkeeping:
  // remove `pendingID` if and only if it exists, so `pendingReservationCount` decreases by one exactly in that case. An
  // unknown or already-released ID is an exact no-op. Release never writes the store, and leaves `loadState` and
  // `accounts` unchanged. This is why cancellation/failure/quit cleanup always executes and has no `try?` or
  // cleanup-error branch.
  // `finalizeAdd` is different: it is the durable catalog mutation after performStore has committed the credential. It
  // throws `AccountCatalogError.catalogUnreadable` when the catalog is ALREADY .unreadable, which it can answer at once;
  // the coordinator maps that throw → `AccountFlowFailure.storeFailed`, releases the memory-only reservation
  // nonthrowingly, and the unreferenced envelope is reclaimed on the next `.loaded` launch.
  // It cannot throw for the write it schedules, because that write runs on the store's queue and this call must not
  // block the main thread waiting for it. A write that fails afterwards takes the row back out and flips .loadState
  // to .unreadable, which the panel renders as the account-list-unavailable takeover, so the failure reaches the
  // user — one write later, through the catalog's own state rather than through this throw.
  func remove(_ id: AccountID); func rename(_ id: AccountID, to name: String); func reorder(_ orderedIDs: [AccountID])
  // The optimistic authorization mutations. Both apply the change to memory and schedule the
  // durable write; neither performs it.
  func markConnected(_ id: AccountID, revision: CredentialRevision)
  func markNeedsReauthentication(_ id: AccountID, failedRevision: CredentialRevision?)
  // Which provider account a row's grant belongs to, and whether that is in doubt. This is what
  // makes `ProviderIdentityEnrollment` able to say "you already added this account": a row with no
  // identity cannot take part in that check, and a row whose provider was never asked
  // starts without one. Only `Reconnect.settle` calls it, with what the reconnect rule decided.
  func recordProviderIdentity(_ identity: ProviderAccountIdentity?, inDoubt: Bool, for id: AccountID)
  // Every catalog mutation is optimistic in memory and durable later, because the write runs on the
  // store's own queue and this protocol is @MainActor. This waits for the outcome of every write
  // scheduled BEFORE the call. It never waits on a write scheduled after it, so it cannot chase a
  // moving queue and cannot be starved by ongoing edits.
  // The shutdown path owns this: quit and uninstall call it, before the store closes, so a write in
  // progress at termination is completed rather than dropped. A conformer with no durable store
  // implements it as a no-op.
  func drainPendingCommits() async }

public nonisolated enum AccountCatalogError: Error, Sendable {
  case accountLimitReached(maximum: Int)   // maximum == qotaFolioMaximumAccounts, counting live rows + pending reservations
  case catalogUnreadable }

public nonisolated enum CatalogLoadState: Equatable, Sendable { case loading; case missing; case loaded; case unreadable }

public nonisolated enum CatalogRecoveryAdvisory: Equatable, Sendable {
  case credentialsWithoutCatalog(count: Int)   // the Keychain ANSWERED: N sign-ins survive a missing or unreadable list — "do not re-authorize"
  // The list is missing or unreadable AND the credential store could not be read. A SEPARATE CASE, not `count: Int?` —
  // these are different FACTS with different user instructions ("N survive" vs "we could not check; do NOT assume they are
  // gone"), an optional count forces the panel to branch inside the case anyway, AND it lets the panel render the survivors-copy with
  // a blank number: false reassurance with extra steps. Copy owned by the panel; NEVER a deletion, NEVER auto-repair.
  case credentialStoreUnreachable }
