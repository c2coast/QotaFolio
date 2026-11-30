import Foundation
import QotaFolioCore

public nonisolated protocol BrowserOpening: Sendable {
  func open(_ url: URL) async -> Bool
}

public nonisolated protocol MonotonicClock: Sendable {
  var now: ContinuousClock.Instant { get }
  func sleep(until deadline: ContinuousClock.Instant) async throws
}

public nonisolated extension MonotonicClock {
  func elapsedMS(since start: ContinuousClock.Instant) -> Int {
    let (seconds, attoseconds) = start.duration(to: now).components
    guard seconds > 0 || (seconds == 0 && attoseconds >= 0) else { return 0 }
    guard seconds <= (Int64.max - 1000) / 1000 else { return .max }
    return Int(seconds * 1000 + attoseconds / 1_000_000_000_000_000)
  }
}

public nonisolated protocol RandomBytesGenerating: Sendable {
  func bytes(_ count: Int) -> Data
}

public nonisolated protocol AnthropicCallbackListening: Sendable {
  func startIPv4Only(expectedState: SecretString) async throws -> AnthropicListenerReady
  func awaitCallback() async throws -> AnthropicCallbackOutcome
  func stop() async
}

public nonisolated struct AnthropicListenerReady: Sendable {
  public let port: UInt16
  public let redirectURI: URL

  public init(port: UInt16, redirectURI: URL) {
    self.port = port
    self.redirectURI = redirectURI
  }
}

// This is `public`, so its shape is exported to every consumer of
// QotaFolioKit, and it carries a LIVE authorization code. The payload is the carrier type.
public nonisolated enum AnthropicCallbackOutcome: Sendable {
  case authorized(code: SecretString)
  case denied
}
