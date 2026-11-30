import Foundation
import QotaFolioCore

public nonisolated enum CancellableHTTPResult: Sendable {
  case response(Data, HTTPURLResponse)
  case failure(HTTPTransportError)
  case cancelled
}

/// A repeatable, cancellation-aware observation of one HTTP operation.
/// The operation closure is consumed once by a shared Task; all observers await that Task.
public nonisolated final class CancellableHTTPRequest: Sendable {
  public let id: UsageRequestID

  private let terminalTask: Task<CancellableHTTPResult, Never>
  private let cancellation: RequestCancellationGate

  init(
    id: UsageRequestID,
    onCancel: @escaping @Sendable () -> Void = {},
    operation: @escaping @Sendable () async -> CancellableHTTPResult
  ) {
    self.id = id
    self.cancellation = RequestCancellationGate(onCancel)
    self.terminalTask = Task { @concurrent in
      await operation()
    }
  }

  init(id: UsageRequestID, terminal: CancellableHTTPResult) {
    self.id = id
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
  func start(
    _ request: URLRequest,
    id: UsageRequestID,
    maxResponseBytes: Int
  ) -> CancellableHTTPRequest
}

public nonisolated extension CancellableHTTPTransport {
  func send(
    _ request: URLRequest,
    maxResponseBytes: Int
  ) async throws -> (Data, HTTPURLResponse) {
    let handle = start(
      request,
      id: UsageRequestID(rawValue: UUID()),
      maxResponseBytes: maxResponseBytes
    )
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

public nonisolated struct AnyCancellableHTTPTransport: CancellableHTTPTransport {
  private let base: any CancellableHTTPTransport

  public init(_ base: any CancellableHTTPTransport) {
    self.base = base
  }

  public func send(
    _ request: URLRequest,
    maxResponseBytes: Int
  ) async throws -> (Data, HTTPURLResponse) {
    try await base.send(request, maxResponseBytes: maxResponseBytes)
  }

  public func start(
    _ request: URLRequest,
    id: UsageRequestID,
    maxResponseBytes: Int
  ) -> CancellableHTTPRequest {
    base.start(request, id: id, maxResponseBytes: maxResponseBytes)
  }
}
