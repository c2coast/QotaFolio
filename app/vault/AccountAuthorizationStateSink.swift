import Kit
import QotaFolioModel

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
