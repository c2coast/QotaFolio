import Foundation

public nonisolated enum PollStaleReason: Equatable, Sendable {
  case rateLimited(retryAt: Date?)
  case temporarilyUnavailable
  case invalidPayload
  case authorizationRejectedAfterRefresh
  case storageTemporarilyUnavailable
  case credentialUnreadable            // corrupt / unknown Keychain envelope — distinct from AccountPollPhase.configurationFailure, which is a genuine persistent misconfiguration
}

public nonisolated enum AccountPollPhase: Equatable, Sendable {
  case waitingForFirstSnapshot
  case current
  case stale(PollStaleReason)
  case suspendedForReauthentication
  case configurationFailure
}

/// An account's status on the panel: how its last asking left it.
public nonisolated struct AccountPollStatus: Equatable, Sendable {
  public let phase: AccountPollPhase
  // The synthesized memberwise init of a public struct is internal, and the Collector, which writes it, is in another module.
  public init(phase: AccountPollPhase) { self.phase = phase }
}
