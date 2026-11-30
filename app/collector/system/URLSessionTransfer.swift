import Foundation
import QotaFolioCore
import Synchronization

/// One provider HTTP transfer: the per-request state behind a single `URLSessionDataTask`.
///
/// The data task is created lazily, by `result()`, and only when the transfer has not already been
/// cancelled. That ordering is what makes cancel-before-start terminal on its own: no task is
/// created, nothing is registered with the router, no byte reaches the network, and `cancel()`
/// itself resumes the waiting continuation. Nothing on that path waits for a delegate callback.
///
/// Once the task is resumed, URLSession owns the terminal transition and always delivers one, with
/// `timeoutIntervalForResource` as the hard bound. Waiting for that callback is the URLSession
/// contract for a running transfer, not a hope: it is the only path that can tell the drain the
/// socket is finished with.
///
/// This type deliberately has no `deinit`. It owns no releasable resource: the session belongs to
/// the transport and is released there, the data task belongs to the session, and the continuation
/// cannot outlive the transfer because the task awaiting it holds the transfer.
nonisolated final class ChunkedURLSessionRequest: Sendable {
  private struct State: Sendable {
    var task: URLSessionDataTask?
    var response: HTTPURLResponse?
    var body: Data
    var pendingFailure: HTTPTransportError?
    var cancellationRequested = false
    var transferBegun = false
    var continuation: CheckedContinuation<CancellableHTTPResult, Never>?
    var terminal: CancellableHTTPResult?

    init(maxResponseBytes: Int) {
      body = Data()
      body.reserveCapacity(min(max(maxResponseBytes, 0), 64 * 1024))
    }
  }

  private typealias Completion = (
    CancellableHTTPResult,
    CheckedContinuation<CancellableHTTPResult, Never>?
  )

  private let session: URLSession
  private let router: ChunkedResponseRouter
  private let request: URLRequest
  private let maxResponseBytes: Int
  private let effectiveMaxResponseBytes: Int
  private let onDataChunk: (@Sendable (Int) -> Void)?
  private let state: Mutex<State>

  init(
    session: URLSession,
    router: ChunkedResponseRouter,
    request: URLRequest,
    maxResponseBytes: Int,
    onDataChunk: (@Sendable (Int) -> Void)?
  ) {
    self.session = session
    self.router = router
    self.request = request
    self.maxResponseBytes = maxResponseBytes
    self.effectiveMaxResponseBytes = max(maxResponseBytes, 0)
    self.onDataChunk = onDataChunk
    self.state = Mutex(State(maxResponseBytes: maxResponseBytes))
  }

  private enum Step: Sendable {
    case deliver(CancellableHTTPResult)
    case beginTransfer
  }

  func result() async -> CancellableHTTPResult {
    await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        let step = state.withLock { state -> Step in
          if let terminal = state.terminal {
            return .deliver(terminal)
          }
          precondition(state.continuation == nil)
          guard !state.cancellationRequested else {
            // Cancelled before this call, and no task exists, so record the outcome here.
            state.terminal = .cancelled
            return .deliver(.cancelled)
          }
          state.continuation = continuation
          state.transferBegun = true
          return .beginTransfer
        }

        switch step {
        case .deliver(let terminal):
          continuation.resume(returning: terminal)
        case .beginTransfer:
          beginTransfer()
        }
      }
    } onCancel: {
      cancel()
    }
  }

  func cancel() {
    let outcome = state.withLock { state -> (URLSessionDataTask?, Completion?) in
      guard state.terminal == nil, !state.cancellationRequested else {
        return (nil, nil)
      }
      state.cancellationRequested = true
      guard !state.transferBegun else {
        // `result()` owns the task. If it is already resumed, URLSession delivers the terminal
        // transition; if it has not created the task yet, `beginTransfer` reads this flag and
        // never resumes one.
        return (state.task, nil)
      }
      // Cancelled before any transfer began. No task exists, none will be created, and no delegate
      // callback is coming, so this call owns the terminal transition.
      return (nil, Self.finish(&state, with: .cancelled))
    }
    outcome.0?.cancel()
    Self.deliver(outcome.1)
  }

  /// Creates, registers and resumes the data task. Runs with no lock held.
  private func beginTransfer() {
    let task = session.dataTask(with: request)
    let identifier = task.taskIdentifier
    // Registration precedes `resume()`. A suspended task produces no delegate callback, so no
    // callback can arrive for `identifier` before the router can route it.
    router.register(self, forTaskIdentifier: identifier)

    let outcome = state.withLock { state -> (URLSessionDataTask?, Completion?) in
      guard state.terminal == nil, !state.cancellationRequested else {
        return (nil, Self.finish(&state, with: .cancelled))
      }
      state.task = task
      return (task, nil)
    }

    guard let resumable = outcome.0 else {
      // Cancellation landed while the task was being created. Deregister on this edge rather than
      // waiting for the completion callback of a task that never ran.
      router.deregister(taskIdentifier: identifier)
      task.cancel()
      Self.deliver(outcome.1)
      return
    }
    resumable.resume()
  }

  func refuseRedirect(status: Int) -> URLSessionDataTask? {
    state.withLock { state in
      guard state.terminal == nil,
            state.pendingFailure == nil,
            !state.cancellationRequested
      else {
        return nil
      }
      state.pendingFailure = .redirectNotFollowed(status: status)
      return state.task
    }
  }

  func evaluate(response: URLResponse) -> URLSession.ResponseDisposition {
    state.withLock { state in
      guard state.terminal == nil,
            state.pendingFailure == nil,
            !state.cancellationRequested
      else {
        return .cancel
      }
      guard let http = response as? HTTPURLResponse else {
        state.pendingFailure = .invalidResponse
        return .cancel
      }
      guard !(300..<400).contains(http.statusCode) else {
        state.pendingFailure = .redirectNotFollowed(status: http.statusCode)
        return .cancel
      }
      state.response = http
      return .allow
    }
  }

  /// Appends one response chunk. Returns true when the byte cap has been exceeded.
  func append(_ data: Data) -> Bool {
    onDataChunk?(data.count)
    return state.withLock { state -> Bool in
      guard state.terminal == nil,
            state.pendingFailure == nil,
            !state.cancellationRequested
      else {
        return false
      }

      let remaining = effectiveMaxResponseBytes - state.body.count
      guard data.count <= remaining else {
        state.pendingFailure = .responseTooLarge(limit: maxResponseBytes)
        return true
      }
      state.body.append(data)
      return false
    }
  }

  func complete(error: (any Error)?) {
    let completion = state.withLock { state -> Completion? in
      guard state.terminal == nil else {
        return nil
      }

      let result: CancellableHTTPResult
      if let pendingFailure = state.pendingFailure {
        result = .failure(pendingFailure)
      } else if state.cancellationRequested {
        result = .cancelled
      } else if let urlError = error as? URLError, urlError.code == .cancelled {
        result = .cancelled
      } else if let urlError = error as? URLError {
        result = .failure(.transport(underlying: urlError))
      } else if error != nil {
        result = .failure(.transport(underlying: URLError(.unknown)))
      } else if let response = state.response {
        result = .response(state.body, response)
      } else {
        result = .failure(.invalidResponse)
      }

      return Self.finish(&state, with: result)
    }
    Self.deliver(completion)
  }

  /// Records the single terminal outcome and hands back the waiting continuation, if any.
  /// Returns nil when a terminal outcome was already recorded.
  private static func finish(
    _ state: inout State,
    with result: CancellableHTTPResult
  ) -> Completion? {
    guard state.terminal == nil else { return nil }
    state.terminal = result
    state.task = nil
    state.response = nil
    state.body = Data()
    let continuation = state.continuation
    state.continuation = nil
    return (result, continuation)
  }

  private static func deliver(_ completion: Completion?) {
    guard let completion else { return }
    completion.1?.resume(returning: completion.0)
  }
}
