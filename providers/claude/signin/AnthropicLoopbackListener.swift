import Foundation
import Network
import QotaFolioCore

actor AnthropicLoopbackListener {
  private static let applicationReaderLimit = 8
  private static let frameworkConnectionLimit = 32
  private static let headerReadTimeout: Duration = .seconds(2)

  private let queue = DispatchQueue(label: "net.c2coast.QotaFolio.anthropic-loopback")
  private let listenerFactory: @Sendable (NWParameters) throws -> NWListener

  private var listener: NWListener?
  private var readyValue: AnthropicListenerReady?
  private var expectedState: SecretString?   // the live CSRF state of an in-flight transaction; the exact-callback validation below depends on its secrecy
  private var claimedOutcome: AnthropicCallbackOutcome?
  private var terminalState: TerminalState?
  private var startContinuation: CheckedContinuation<AnthropicListenerReady, any Error>?
  private var callbackContinuation: CheckedContinuation<AnthropicCallbackOutcome, any Error>?
  private var readers = [UUID: LoopbackConnectionReader]()
  private var incompleteReaderOrder = [UUID]()

  init() {
    self.listenerFactory = { parameters in
      try NWListener(using: parameters, on: .any)
    }
  }

  func startIPv4Only(expectedState: SecretString) async throws -> AnthropicListenerReady {
    guard !expectedState.isEmpty else {
      throw AnthropicLoopbackListenerError.stateChanged
    }
    return try await start(expectedState: expectedState)
  }

  private func start(expectedState: SecretString) async throws -> AnthropicListenerReady {
    try throwIfTerminal()
    guard listener == nil, startContinuation == nil, readyValue == nil else {
      throw AnthropicLoopbackListenerError.alreadyStarted
    }

    guard self.expectedState == nil || self.expectedState == expectedState else {
      throw AnthropicLoopbackListenerError.stateChanged
    }
    // Actor isolation makes this assignment atomic with respect to connection
    // evaluation. It happens before the listener can accept a browser callback.
    self.expectedState = expectedState

    let parameters = NWParameters.tcp
    parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    parameters.allowLocalEndpointReuse = false
    parameters.acceptLocalOnly = true

    let newListener: NWListener
    do {
      newListener = try listenerFactory(parameters)
    } catch {
      terminalState = .failed
      throw AnthropicLoopbackListenerError.unavailable
    }
    newListener.newConnectionLimit = Self.frameworkConnectionLimit
    listener = newListener

    newListener.stateUpdateHandler = { [weak self] state in
      guard let self else { return }
      Task {
        await self.handleListenerState(state)
      }
    }
    newListener.newConnectionHandler = { [weak self] connection in
      guard let self else {
        connection.cancel()
        return
      }
      Task {
        await self.accept(connection)
      }
    }

    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      return try await withCheckedThrowingContinuation { continuation in
        startContinuation = continuation
        if Task.isCancelled {
          startContinuation = nil
          listener = nil
          terminalState = .cancelled
          newListener.cancel()
          continuation.resume(throwing: CancellationError())
        } else {
          newListener.start(queue: queue)
        }
      }
    } onCancel: {
      Task {
        await self.cancelStartWait()
      }
    }
  }

  func awaitCallback() async throws -> AnthropicCallbackOutcome {
    if let terminalState {
      return try terminalState.outcome()
    }
    guard readyValue != nil else {
      throw AnthropicLoopbackListenerError.notStarted
    }
    guard expectedState != nil else {
      throw AnthropicLoopbackListenerError.stateNotArmed
    }
    guard callbackContinuation == nil else {
      throw AnthropicLoopbackListenerError.callbackWaitAlreadyActive
    }

    return try await withTaskCancellationHandler {
      try Task.checkCancellation()
      return try await withCheckedThrowingContinuation { continuation in
        if let terminalState {
          continuation.resume(with: terminalState.result)
        } else if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
        } else {
          callbackContinuation = continuation
        }
      }
    } onCancel: {
      Task {
        await self.cancelCallbackWait()
      }
    }
  }

  func stop() async {
    await terminate(as: .cancelled)
  }

  private func handleListenerState(_ state: NWListener.State) async {
    guard terminalState == nil else { return }

    switch state {
    case .ready:
      guard let listener, let port = listener.port else {
        await failListener()
        return
      }
      let numericPort = port.rawValue
      guard numericPort > 0 else {
        await failListener()
        return
      }
      let redirectString = String(
        format: AnthropicWire.redirectURITemplate,
        Int(numericPort)
      )
      guard let redirectURI = URL(string: redirectString) else {
        await failListener()
        return
      }
      let ready = AnthropicListenerReady(port: numericPort, redirectURI: redirectURI)
      readyValue = ready
      resumeStart(returning: ready)

    case .failed, .waiting, .cancelled:
      // Explicit stop/completion sets terminalState before cancelling the listener.
      // Reaching these states without a terminal state is an unexpected listener loss.
      await failListener()

    case .setup:
      break

    @unknown default:
      await failListener()
    }
  }

  private func accept(_ connection: NWConnection) async {
    guard listener != nil, terminalState == nil, claimedOutcome == nil else {
      connection.cancel()
      return
    }

    var evictedReader: LoopbackConnectionReader?
    if readers.count >= Self.applicationReaderLimit {
      guard let oldestID = incompleteReaderOrder.first else {
        // All admitted readers have complete requests in their bounded response path.
        // Keep the resource cap rather than admitting an unbounded ninth reader.
        connection.cancel()
        return
      }
      incompleteReaderOrder.removeFirst()
      evictedReader = readers.removeValue(forKey: oldestID)
    }

    let id = UUID()
    let reader = LoopbackConnectionReader(
      id: id,
      connection: connection,
      queue: queue,
      maximumBytes: AnthropicWire.callbackRequestMaxBytes,
      headerReadTimeout: Self.headerReadTimeout,
      listener: self
    )
    readers[id] = reader
    incompleteReaderOrder.append(id)

    // State was updated before suspension, so reentrant accepts still observe a hard
    // application-level cap. A reader evicted before its delayed start sees `finished`.
    if let evictedReader {
      await evictedReader.cancel()
    }
    await reader.start()
  }

  func evaluate(_ id: UUID, data: Data) -> LoopbackEvaluation {
    guard terminalState == nil, claimedOutcome == nil, readers[id] != nil else {
      return .discard
    }
    incompleteReaderOrder.removeAll { $0 == id }

    guard let readyValue, let expectedState else {
      return .reply(.badRequest)
    }

    let parsed = LoopbackRequestParser.parse(
      data,
      expectedPort: readyValue.port,
      expectedState: expectedState
    )
    switch parsed {
    case .authorized(let code):
      let outcome = AnthropicCallbackOutcome.authorized(code: code)
      claimedOutcome = outcome
      return .claim(outcome: outcome, response: .success)
    case .denied:
      let outcome = AnthropicCallbackOutcome.denied
      claimedOutcome = outcome
      return .claim(outcome: outcome, response: .denied)
    case .badRequest:
      return .reply(.badRequest)
    case .notFound:
      return .reply(.notFound)
    }
  }

  func claimResponseDidFinish(_ outcome: AnthropicCallbackOutcome) async {
    guard terminalState == nil, claimedOutcome != nil else { return }
    terminalState = .completed(outcome)

    let pendingCallback = callbackContinuation
    callbackContinuation = nil
    let activeListener = listener
    listener = nil

    let activeReaders = Array(readers.values)
    readers.removeAll()
    incompleteReaderOrder.removeAll()

    activeListener?.cancel()
    for reader in activeReaders {
      await reader.cancel()
    }
    pendingCallback?.resume(returning: outcome)
  }

  func readerDidFinish(_ id: UUID) {
    readers.removeValue(forKey: id)
    incompleteReaderOrder.removeAll { $0 == id }
  }

  private func failListener() async {
    await terminate(as: .failed)
  }

  private func cancelStartWait() async {
    await terminate(as: .cancelled)
  }

  private func cancelCallbackWait() async {
    await terminate(as: .cancelled)
  }

  private func terminate(as requestedState: TerminalState) async {
    switch terminalState {
    case nil:
      terminalState = requestedState
    case .some(.failed), .some(.completed):
      break
    case .some(.cancelled):
      if case .failed = requestedState {
        terminalState = .failed
      }
    }

    let activeListener = listener
    let pendingStart = startContinuation
    let pendingCallback = callbackContinuation
    listener = nil
    startContinuation = nil
    callbackContinuation = nil

    let activeReaders = Array(readers.values)
    readers.removeAll()
    incompleteReaderOrder.removeAll()

    activeListener?.cancel()
    for reader in activeReaders {
      await reader.cancel()
    }

    let result = terminalState?.result ?? .failure(CancellationError())
    pendingStart?.resume(throwing: result.failure ?? CancellationError())
    pendingCallback?.resume(with: result)
  }

  private func throwIfTerminal() throws {
    guard let terminalState else { return }
    switch terminalState {
    case .failed:
      throw AnthropicLoopbackListenerError.unavailable
    case .cancelled:
      throw CancellationError()
    case .completed:
      throw AnthropicLoopbackListenerError.alreadyStarted
    }
  }

  private func resumeStart(returning value: AnthropicListenerReady) {
    let continuation = startContinuation
    startContinuation = nil
    continuation?.resume(returning: value)
  }
}

private nonisolated enum TerminalState: Sendable {
  case failed
  case cancelled
  case completed(AnthropicCallbackOutcome)

  var result: Result<AnthropicCallbackOutcome, any Error> {
    switch self {
    case .failed:
      .failure(AnthropicLoopbackListenerError.unavailable)
    case .cancelled:
      .failure(CancellationError())
    case .completed(let outcome):
      .success(outcome)
    }
  }

  func outcome() throws -> AnthropicCallbackOutcome {
    try result.get()
  }
}

private nonisolated extension Result where Failure == any Error {
  var failure: (any Error)? {
    guard case .failure(let error) = self else { return nil }
    return error
  }
}

private nonisolated enum AnthropicLoopbackListenerError: Error, Sendable {
  case alreadyStarted
  case notStarted
  case stateNotArmed
  case callbackWaitAlreadyActive
  case stateChanged
  case unavailable
}

extension AnthropicLoopbackListener: AnthropicCallbackListening {}
