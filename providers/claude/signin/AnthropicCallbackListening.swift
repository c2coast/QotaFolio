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

/// What the loopback listener heard. It is public, so every importer of QotaFolioKit sees its shape, and
/// it carries a live authorization code: the code is a `SecretString`, which never prints.
public nonisolated enum AnthropicCallbackOutcome: Sendable {
  case authorized(code: SecretString)
  case denied
}
