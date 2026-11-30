import Foundation
import QotaFolioCore
import Synchronization

public nonisolated enum CancellableHTTPResult: Sendable {
  case response(Data, HTTPURLResponse)
  case failure(HTTPTransportError)
  case cancelled
}

/// A repeatable, cancellation-aware observation of one HTTP operation.
/// The operation closure is consumed once by a shared Task; all observers await that Task.
public nonisolated final class CancellableHTTPRequest: Sendable {
  private let terminalTask: Task<CancellableHTTPResult, Never>
  private let cancellation: RequestCancellationGate

  init(
    onCancel: @escaping @Sendable () -> Void = {},
    operation: @escaping @Sendable () async -> CancellableHTTPResult
  ) {
    self.cancellation = RequestCancellationGate(onCancel)
    self.terminalTask = Task { @concurrent in
      await operation()
    }
  }

  init(terminal: CancellableHTTPResult) {
    self.cancellation = RequestCancellationGate({})
    self.terminalTask = Task { @concurrent in terminal }
  }

  public func result() async -> CancellableHTTPResult {
    await terminalTask.value
  }

  public func cancel() {
    cancellation.cancel()
    terminalTask.cancel()
  }

  public func cancelAndDrain() async -> CancellableHTTPResult {
    cancel()
    return await terminalTask.value
  }
}

public nonisolated protocol CancellableHTTPTransport: HTTPTransport {
  func start(_ request: URLRequest, maxResponseBytes: Int) -> CancellableHTTPRequest
}

public nonisolated extension CancellableHTTPTransport {
  func send(
    _ request: URLRequest,
    maxResponseBytes: Int
  ) async throws -> (Data, HTTPURLResponse) {
    let handle = start(request, maxResponseBytes: maxResponseBytes)
    let result = await withTaskCancellationHandler {
      await handle.result()
    } onCancel: {
      handle.cancel()
    }

    if Task.isCancelled {
      _ = await handle.cancelAndDrain()
      throw CancellationError()
    }

    switch result {
    case .response(let data, let response):
      return (data, response)
    case .failure(let error):
      throw error
    case .cancelled:
      throw CancellationError()
    }
  }
}

/// Runs a request's cancellation once, whoever asks first: the caller, or the task that is cancelled.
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
