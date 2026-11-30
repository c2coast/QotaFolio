import Foundation
import QotaFolioCore
import Synchronization

/// The single `URLSessionDataDelegate` behind the transport's one session.
///
/// It routes callbacks to the transfer that owns the task and holds nothing else. Every registered
/// transfer is removed on its terminal edge — completion, or cancellation that lands while the task
/// is being created — so the registry returns to empty after every request.
nonisolated final class ChunkedResponseRouter: NSObject, URLSessionDataDelegate, Sendable {
  private let transfers = Mutex<[Int: ChunkedURLSessionRequest]>([:])

  func register(_ transfer: ChunkedURLSessionRequest, forTaskIdentifier identifier: Int) {
    transfers.withLock { transfers in
      transfers[identifier] = transfer
    }
  }

  func deregister(taskIdentifier identifier: Int) {
    transfers.withLock { transfers in
      _ = transfers.removeValue(forKey: identifier)
    }
  }

  /// The number of transfers the delegate is currently holding on the session's behalf.
  var registeredTransferCount: Int {
    transfers.withLock { $0.count }
  }

  private func transfer(forTaskIdentifier identifier: Int) -> ChunkedURLSessionRequest? {
    transfers.withLock { $0[identifier] }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    _ = session
    _ = request
    // Every redirect is refused, including one for a task this router cannot place. Following a 3xx
    // would carry the Authorization header to whatever host the response names.
    let dataTask = transfer(forTaskIdentifier: task.taskIdentifier)?
      .refuseRedirect(status: response.statusCode)
    completionHandler(nil)
    dataTask?.cancel()
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive response: URLResponse,
    completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
  ) {
    _ = session
    guard let transfer = transfer(forTaskIdentifier: dataTask.taskIdentifier) else {
      completionHandler(.cancel)
      dataTask.cancel()
      return
    }
    let disposition = transfer.evaluate(response: response)
    completionHandler(disposition)
    if disposition == .cancel {
      dataTask.cancel()
    }
  }

  func urlSession(
    _ session: URLSession,
    dataTask: URLSessionDataTask,
    didReceive data: Data
  ) {
    _ = session
    guard let transfer = transfer(forTaskIdentifier: dataTask.taskIdentifier) else {
      dataTask.cancel()
      return
    }
    if transfer.append(data) {
      dataTask.cancel()
    }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: (any Error)?
  ) {
    _ = session
    let transfer = transfers.withLock { transfers in
      transfers.removeValue(forKey: task.taskIdentifier)
    }
    transfer?.complete(error: error)
  }
}

/// The provider transport: one `URLSession` and one delegate for every request it will ever make.
///
/// URLSession keeps its HTTP connection pool and its TLS session-ticket cache per session, so a
/// session that lives for one request can reuse nothing and every poll pays a cold handshake. This
/// session is built once and lives as long as the transport, which is the whole process in the
/// shipping app. That also removes the per-request invalidation obligation entirely: no request
/// creates a session, so no request has to tear one down.
///
/// `URLSessionConfiguration.default` rather than `.ephemeral` is what keeps the ticket cache warm.
/// The explicit cache, cookie and credential settings below give the same privacy posture that
/// `.ephemeral` provided.
public nonisolated final class CancellableURLSessionTransport: CancellableHTTPTransport, Sendable {
  private let session: URLSession
  private let router: ChunkedResponseRouter
  private let onDataChunk: (@Sendable (Int) -> Void)?

  public convenience init(requestTimeout: TimeInterval = 60) {
    self.init(requestTimeout: requestTimeout, onDataChunk: nil)
  }

  init(
    requestTimeout: TimeInterval = 60,
    onDataChunk: (@Sendable (Int) -> Void)?
  ) {
    let timeout = max(1, requestTimeout)
    let configuration = URLSessionConfiguration.default
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.urlCache = nil
    configuration.httpShouldSetCookies = false
    configuration.httpCookieStorage = nil
    configuration.urlCredentialStorage = nil
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout

    let router = ChunkedResponseRouter()
    self.router = router
    self.onDataChunk = onDataChunk
    self.session = URLSession(
      configuration: configuration,
      delegate: router,
      delegateQueue: nil
    )
  }

  deinit {
    // A delegate-backed URLSession holds its delegate until it is invalidated. This is the one
    // release the transport owes, it belongs to the object that created the session, and it does
    // not depend on any callback arriving. In-flight tasks still deliver their completions.
    session.finishTasksAndInvalidate()
  }

  /// Transfers the delegate is currently holding. Returns to zero after every request, including
  /// every cancelled one.
  var inFlightTransferCount: Int {
    router.registeredTransferCount
  }

  /// The delegate this transport owns. Its lifetime is the transport's: the session holds it until
  /// `deinit` invalidates the session.
  var responseRouter: ChunkedResponseRouter {
    router
  }

  /// Builds the transfer without the `CancellableHTTPRequest` wrapper.
  ///
  /// `start(_:id:maxResponseBytes:)` is exactly this plus the wrapper, so the cancel-before-start
  /// path is addressable without racing the wrapper's task.
  func makeTransfer(
    _ request: URLRequest,
    maxResponseBytes: Int
  ) -> ChunkedURLSessionRequest {
    ChunkedURLSessionRequest(
      session: session,
      router: router,
      request: request,
      maxResponseBytes: maxResponseBytes,
      onDataChunk: onDataChunk
    )
  }

  public func start(
    _ request: URLRequest,
    id: UsageRequestID,
    maxResponseBytes: Int
  ) -> CancellableHTTPRequest {
    let transfer = makeTransfer(request, maxResponseBytes: maxResponseBytes)
    return CancellableHTTPRequest(
      id: id,
      onCancel: { transfer.cancel() },
      operation: { await transfer.result() }
    )
  }
}
