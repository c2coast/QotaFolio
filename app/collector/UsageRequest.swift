import Foundation
import QotaFolioCore
import Synchronization

public nonisolated struct UsageRequestID: RawRepresentable, Hashable, Sendable, Comparable {
  public let rawValue: UUID

  public init(rawValue: UUID) {
    self.rawValue = rawValue
  }

  public static func < (lhs: UsageRequestID, rhs: UsageRequestID) -> Bool {
    lhs.rawValue.uuidString < rhs.rawValue.uuidString
  }
}

public nonisolated enum UsageRequestResult: Sendable {
  case success(UsageSnapshot)
  case failure(UsageProviderError)
  case cancelled
}

/// What one usage request came back with: its result, and the provider's answer whole, the body as it
/// arrived, when one arrived. The Recorder keeps the answer beside the asking, whatever the result.
public nonisolated struct UsageRequestReply: Sendable {
  public let result: UsageRequestResult
  public let answer: Data?

  public init(result: UsageRequestResult, answer: Data?) {
    self.result = result
    self.answer = answer
  }
}

nonisolated final class RequestCancellationGate: Sendable {
  private let action: Mutex<(@Sendable () -> Void)?>

  init(_ action: @escaping @Sendable () -> Void) {
    self.action = Mutex(action)
  }

  func cancel() {
    let action = action.withLock { action -> (@Sendable () -> Void)? in
      defer { action = nil }
      return action
    }
    action?()
  }
}

/// A repeatable, cancellation-aware observation of one usage operation.
/// Construction stays inside QotaFolioKit so every accepted production request has these semantics.
public nonisolated final class CancellableUsageRequest: Sendable {
  public let id: UsageRequestID

  private let terminalTask: Task<UsageRequestReply, Never>
  private let cancellation: RequestCancellationGate

  init(
    id: UsageRequestID,
    onCancel: @escaping @Sendable () -> Void = {},
    operation: @escaping @Sendable () async -> UsageRequestReply
  ) {
    self.id = id
    self.cancellation = RequestCancellationGate(onCancel)
    self.terminalTask = Task { @concurrent in
      await operation()
    }
  }

  /// A request that ended before it was sent, so no answer came.
  init(id: UsageRequestID, terminal: UsageRequestResult) {
    self.id = id
    self.cancellation = RequestCancellationGate({})
    self.terminalTask = Task { @concurrent in UsageRequestReply(result: terminal, answer: nil) }
  }

  public func reply() async -> UsageRequestReply {
    await terminalTask.value
  }

  public func cancel() {
    cancellation.cancel()
    terminalTask.cancel()
  }
}

public nonisolated protocol ProductionUsageProvider: Sendable {
  var provider: AccountProvider { get }

  /// Starts one usage GET.
  ///
  /// The trigger travels with the request because the request has to decide something with it:
  /// `ProviderNetworkConstraints` reads it to say whether this poll may spend a constrained or
  /// an expensive network path. It is not carried for logging and it is not advisory — a poll
  /// nobody is waiting for does not go out over a tethered phone.
  func startUsageRequest(
    id: UsageRequestID,
    token: ValidAccessToken,
    trigger: PollTrigger
  ) -> CancellableUsageRequest
}

nonisolated extension CancellableUsageRequest {
  /// A usage request over one HTTP request: the edge where both providers' answers arrive. The
  /// provider reads the HTTP result into its own, and the body travels beside it whole.
  convenience init(
    id: UsageRequestID,
    underlying: CancellableHTTPRequest,
    transform: @escaping @Sendable (CancellableHTTPResult) -> UsageRequestResult
  ) {
    self.init(
      id: id,
      onCancel: { underlying.cancel() },
      operation: {
        let http = await underlying.result()
        let answer: Data? = if case .response(let body, _) = http { body } else { nil }
        return UsageRequestReply(result: transform(http), answer: answer)
      }
    )
  }
}
