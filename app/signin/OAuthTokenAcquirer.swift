import Kit

public nonisolated enum OAuthLoginError: Error, Equatable, Sendable {   // Every answer of a sign-in that gave no grant. The coordinator carries it to the screen unchanged, as `AccountFlowFailure.signIn`
  case browserOpenFailed        // A BROWSER SIGN-IN ONLY — thrown when the authorize browser cannot open; the listener is stopped first, so the transaction is dead and the only affordance is retryActiveFlow(). A device-code flow must NEVER throw this: it needs no local browser — a failed open leaves .awaitingDeviceCode LIVE and the panel offers copy-URL from the phase payload.
  case startFailed(DeviceCodeStartFailure)   // flow couldn't BEGIN. The typed payload is what lets the panel render specific copy:
                                             //   .rateLimited  → the device-code request's 429 ⇒ serialize + back off; "Too many attempts, try shortly"
                                             //   .unavailable  → device-code sign-in disabled by the user's security settings or a workspace admin ⇒ an Enterprise
                                             //                   user may be UNABLE to add the account at all; say so specifically, never a mystery error
                                             //   .transport    → network/transport failure at start ⇒ plain "Try again"
  case deadlineExpired          // the provider's deadline: a browser sign-in's transaction or a device code — offer "Try again" / "Get a new code"
  case denied                   // provider auth denial (terminal, no exchange)
  case listenerUnavailable      // the loopback listener could not start, or stopped while the browser was open
  case exchangeFailed           // token exchange rejected (single-use, no auto-retry)
  case scopeNotGranted          // the grant came back short of the ONE permission this app asks for, so it can never read a number. Terminal and distinct from .exchangeFailed: retrying the same sign-in reproduces it, and the user has to approve the permission instead.
}

public nonisolated enum DeviceCodeStartFailure: Equatable, Sendable {
  // `retryAt` is the ABSOLUTE monotonic instant the provider said the caller may try again, or nil when the 429 carried no
  // Retry-After. The client that read the 429 computes it ONCE, from the header and the clock reading it already holds, and
  // every consumer carries it unchanged. Nothing downstream recomputes it and nothing needs an arrival anchor to interpret it.
  //
  // It is deliberately not a Duration. A relative delay is only meaningful together with the instant it was measured from, so
  // a Duration payload forces every consumer to keep that anchor itself — and two rate limits that differ only in WHEN they
  // arrived are then byte-identical, which no consumer can undo. An instant carries its own meaning and makes them distinct.
  case rateLimited(retryAt: ContinuousClock.Instant?)
  case unavailable
  case transport }

public nonisolated protocol OAuthTokenAcquirer: Sendable {
  var provider: Provider { get }
  func acquireTokens(report: @MainActor @Sendable @escaping (AccountFlowPhase) -> Void) async throws -> OAuthTokenSet }
