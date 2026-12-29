// What the vault is asked to keep, what it answers, and what it says when it cannot. The vault is `QotaFolioTokenVault`.
import Kit
import QotaFolioModel

public nonisolated enum TokenVaultError: Error, Sendable {
  case credentialStoreInProgress                                  // a performStore attempt is already active for this account. UNREACHABLE from poller paths — the poller only calls getValidToken/refreshAfterUnauthorized, which never contend for the store slot. Poller: Debug assert + treat as .noReading(.unavailable); never a suspend.
  case temporarilyUnavailable                                     // TRANSIENT refresh/network failure (token-endpoint 5xx / timeout / drop) — preserve credential, retry; poller → .noReading(.unavailable)
  case storageTemporarilyUnavailable                              // Keychain locked / interactionNotAllowed / entitlement — "could not read NOW" ≠ absent; never delete, never mark reauth; poller → .noReading(.keychainUnavailable)
  case credentialUnavailable                                      // no credential for this account (missing, removed, or an account id that names none). Poller → .noReading(.misconfigured), which stops the account: retrying cannot bring a credential back, and there is no rejected lineage to reauthenticate against. Keeping no outcome at all would leave the account on its last one — plausibly a reading — so a number would go on reading as current for an account whose credential is gone.
  case credentialCorrupt                                          // Keychain blob unreadable / unknown envelope schema — explicit failure, never treated as absent; poller → .noReading(.signInUnreadable), distinct from .misconfigured
  case providerMismatch                                           // token-set / acquirer / stored provider disagree. Poller → .noReading(.misconfigured) (a genuine PERSISTENT misconfiguration — the stored provider and the injected provider code disagree; retrying cannot fix it, and it is NOT a credential-lifetime problem, so never .needsSignIn)
  case accountRemoved                                             // the account was deleted during the operation (lifecycle generation advanced). The poller keeps NOTHING of the asking: the account is gone.
  case reauthenticationRequired(failedRevision: CredentialRevision?) }

public nonisolated enum CredentialStorePurpose: Sendable { case add; case reauthenticate }

public nonisolated struct CredentialStoreRequest: Sendable { public let accountID: AccountID; public let provider: AccountProvider; public let purpose: CredentialStorePurpose
  public init(accountID: AccountID, provider: AccountProvider, purpose: CredentialStorePurpose) { self.accountID = accountID; self.provider = provider; self.purpose = purpose } }

public nonisolated struct CredentialStoreReceipt: Sendable { public let accountID: AccountID; public let provider: AccountProvider; public let revision: CredentialRevision
  public init(accountID: AccountID, provider: AccountProvider, revision: CredentialRevision) { self.accountID = accountID; self.provider = provider; self.revision = revision } }

public nonisolated struct CredentialReconcileRecord: Sendable, Equatable {
  public let reference: CredentialReference
  public let accountID: AccountID
  public let provider: AccountProvider
  public let failedRevision: CredentialRevision?
  public init(reference: CredentialReference, accountID: AccountID, provider: AccountProvider, failedRevision: CredentialRevision?) {
    self.reference = reference; self.accountID = accountID; self.provider = provider; self.failedRevision = failedRevision } }

public nonisolated enum StoredCredentialScan: Equatable, Sendable {
  case enumerated(Set<CredentialReference>)
  case unavailable }

// ── THE SAME RULE, ONE LEVEL UP: A PASS THAT COULD NOT FINISH IS NOT THE FACT "THERE WAS NOTHING TO REPAIR".
// `StoredCredentialScan` above forbids the collapse for ONE enumeration. `reconcile(_:)` is a whole pass — an enumeration,
// a read per referenced account, then the deletions and the sink calls those reads justify — and a bare
// `[AccountID: CredentialRevision]` would let an empty map mean BOTH "I finished and there was nothing to repair" AND "I stopped
// because the store would not answer". The root gates on its OWN scan, which closes every shape it can see, and one shape
// stays invisible to it: a pass that aborts on a READ while enumeration still works and leaves no orphan behind — the
// locked-Keychain-with-a-tidy-store case, where the user would be told everything was fine while nothing had been checked.
//
// An enum and not `[AccountID: CredentialRevision]?`: an Optional forces an unwrap, and `?? [:]` restores the exact
// collapse in one innocuous token. With the enum, `?? [:]`, `.isEmpty` and reading the map straight out of the call do not
// compile, a consumer must handle `.aborted`, and `.aborted` cannot be built without naming the refusal observed. A locked
// store with a tidy catalog gives `.aborted(.itemReadRefused, [:])`, the same store unlocked gives `.completed([:])`, and
// the root publishes `.credentialStoreUnreachable` for the first.
//
// There is deliberately NO `var reauthenticated` accessor on the outcome. It would hand back the map without the verdict
// attached, which is `?? [:]` wearing a property name — the one token that undoes everything this type is for.

/// What the credential store refused to do, when a reconciliation pass stopped early.
///
/// Every case is a statement about the STORE and about one operation on it. None of them is ever a statement about a
/// credential: an obstruction never means a credential is absent, wrong or gone, and no caller may act as if it did.
/// The three cases are three different amounts of ignorance, and a pass must say which one it is in.
public nonisolated enum CredentialStoreObstruction: Equatable, Sendable {
  case enumerationRefused   // the store would not list what it holds, so NOTHING is known to be unreferenced and nothing may be deleted
  case itemReadRefused      // it listed, then would not hand back one referenced item's data. THE LOCKED-KEYCHAIN SHAPE: attributes still answer, item data does not. "Could not read NOW" ≠ absent (see `TokenVaultError.storageTemporarilyUnavailable`), so no account may be marked as needing re-authorization from it.
  case itemDeleteRefused }  // every read answered and the store then would not remove a credential the catalog does not reference. The CHECK finished; the REPAIR did not, and an unreferenced credential is still on the device.

/// What one reconciliation pass did, and whether it finished.
///
/// `reauthenticated` carries the same thing in both cases: exactly the revisions whose startup `.markConnected` sink call
/// COMPLETED in this pass, which — because that call is awaited to its durable commit — means the catalog change for each
/// one is already on the device. Orphan deletion and `.markNeedsReauthentication` repairs stay internal and never enter it.
/// It is on `.aborted` too, and not only on `.completed`, because an abort rolls nothing back: a pass that stopped after a
/// repair landed durably still landed it, and dropping it here would leave the polling store disagreeing with a catalog row
/// that is already written. The two read refusals answer before any action is computed, so they always carry an empty map;
/// `.itemDeleteRefused` is the case that can carry a non-empty one, and it must not be modelled as if it could not.
public nonisolated enum CredentialReconcileOutcome: Equatable, Sendable {
  case completed(reauthenticated: [AccountID: CredentialRevision])
  case aborted(CredentialStoreObstruction, reauthenticated: [AccountID: CredentialRevision]) }

/// Ends one grant at the provider that issued it.
///
/// The vault owns this, because the vault is the only thing that holds the refresh token and the
/// secret has no business leaving it. There is no result: a disconnect removes the credential
/// from this Mac whatever the network answers, so no caller may make the local wipe conditional
/// on a call that can fail.
///
/// The rule this app keeps is **never revoke a credential it did not mint** — not "never revoke".
/// Every credential the vault holds came from one of QotaFolio's own sign-in flows, and the app reads no
/// other application's credential store, so there is nothing else here to reach.
public nonisolated protocol GrantRevoking: Sendable {
  var provider: AccountProvider { get }
  func revoke(refreshToken: SecretString) async }
