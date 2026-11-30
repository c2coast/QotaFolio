import Foundation
import QotaFolioCore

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
