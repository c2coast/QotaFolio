import Foundation
import Network

actor LoopbackConnectionReader {
  let id: UUID
  let connection: NWConnection
  let queue: DispatchQueue
  let maximumBytes: Int
  let headerReadTimeout: Duration
  let listener: AnthropicLoopbackListener

  private var buffer = Data()
  private var receiving = false
  private var finished = false
  private var headerDeadlineTask: Task<Void, Never>?

  init(
    id: UUID,
    connection: NWConnection,
    queue: DispatchQueue,
    maximumBytes: Int,
    headerReadTimeout: Duration,
    listener: AnthropicLoopbackListener
  ) {
    self.id = id
    self.connection = connection
    self.queue = queue
    self.maximumBytes = maximumBytes
    self.headerReadTimeout = headerReadTimeout
    self.listener = listener
  }

  func start() {
    guard !finished, headerDeadlineTask == nil else { return }

    let deadline = ContinuousClock.now.advanced(by: headerReadTimeout)
    headerDeadlineTask = Task { [weak self] in
      do {
        try await ContinuousClock().sleep(until: deadline)
      } catch {
        return
      }
      guard let self else { return }
      await self.headerDeadlineReached()
    }

    connection.stateUpdateHandler = { [weak self] state in
      guard let self else { return }
      Task {
        await self.handle(state)
      }
    }
    connection.start(queue: queue)
  }

  func cancel() async {
    finished = true
    let deadlineTask = headerDeadlineTask
    headerDeadlineTask = nil
    deadlineTask?.cancel()
    connection.cancel()
    if let deadlineTask {
      await deadlineTask.value
    }
  }

  private func handle(_ state: NWConnection.State) async {
    guard !finished else { return }
    switch state {
    case .ready:
      receiveNext()
    case .failed, .cancelled:
      await finish()
    case .setup, .preparing, .waiting:
      break
    @unknown default:
      await finish()
    }
  }

  private func receiveNext() {
    guard !finished, !receiving else { return }
    receiving = true
    let remaining = max(1, maximumBytes - buffer.count + 1)
    connection.receive(
      minimumIncompleteLength: 1,
      maximumLength: min(4096, remaining)
    ) { [weak self] data, _, isComplete, error in
      guard let self else { return }
      Task {
        await self.received(data: data, isComplete: isComplete, error: error)
      }
    }
  }

  private func received(data: Data?, isComplete: Bool, error: NWError?) async {
    receiving = false
    guard !finished else { return }
    if error != nil {
      await finish()
      return
    }
    if let data {
      buffer.append(data)
    }
    if buffer.count > maximumBytes {
      await respond(.badRequest, claimedOutcome: nil)
      return
    }

    let delimiter = Data("\r\n\r\n".utf8)
    if let range = buffer.range(of: delimiter) {
      let headerEnd = range.upperBound
      guard headerEnd == buffer.endIndex else {
        await respond(.badRequest, claimedOutcome: nil)
        return
      }
      let evaluation = await listener.evaluate(id, data: buffer)
      switch evaluation {
      case .discard:
        await finish()
      case .reply(let response):
        await respond(response, claimedOutcome: nil)
      case .claim(let outcome, let response):
        await respond(response, claimedOutcome: outcome)
      }
      return
    }

    if isComplete {
      await respond(.badRequest, claimedOutcome: nil)
    } else {
      receiveNext()
    }
  }

  private func respond(
    _ response: LoopbackHTTPResponse,
    claimedOutcome: AnthropicCallbackOutcome?
  ) async {
    guard !finished else { return }
    finished = true

    let deadlineTask = headerDeadlineTask
    headerDeadlineTask = nil
    deadlineTask?.cancel()
    if let deadlineTask {
      await deadlineTask.value
    }

    let wire = response.wireData
    connection.send(
      content: wire,
      contentContext: .finalMessage,
      isComplete: true,
      completion: .contentProcessed { [weak self] _ in
        guard let self else { return }
        Task {
          await self.responseFinished(claimedOutcome: claimedOutcome)
        }
      }
    )
  }

  private func responseFinished(claimedOutcome: AnthropicCallbackOutcome?) async {
    connection.cancel()
    if let claimedOutcome {
      await listener.claimResponseDidFinish(claimedOutcome)
    } else {
      await listener.readerDidFinish(id)
    }
  }

  private func headerDeadlineReached() async {
    guard !finished else { return }
    headerDeadlineTask = nil
    finished = true
    connection.cancel()
    await listener.readerDidFinish(id)
  }

  private func finish() async {
    guard !finished else { return }
    finished = true

    let deadlineTask = headerDeadlineTask
    headerDeadlineTask = nil
    deadlineTask?.cancel()
    connection.cancel()
    if let deadlineTask {
      await deadlineTask.value
    }
    await listener.readerDidFinish(id)
  }
}

nonisolated enum LoopbackEvaluation: Sendable {
  case discard
  case reply(LoopbackHTTPResponse)
  case claim(outcome: AnthropicCallbackOutcome, response: LoopbackHTTPResponse)
}
