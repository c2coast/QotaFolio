import Foundation
import Kit

/// What Claude's sign-in sends that is not an address. Each address is the one `provider.json` names, read from
/// the catalog.
nonisolated enum AnthropicWire {
  static let provider = Kit.Provider.anthropic
  static let token = provider.address("token")!
  static let revoke = provider.address("revoke")!
  static let profile = provider.address("profile")!

  /// A revoke that has not answered by now is one the app stops waiting for. Disconnect
  /// removes the credential from this Mac either way, so nothing is gained by making the
  /// user watch a slow network.
  static let revokeTimeout: TimeInterval = 5

  static let clientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
  static let authorizeURL = "https://claude.ai/oauth/authorize"
  static let profileMaxResponseBytes: Int = 16 * 1024
  static let scope = "user:profile"

  /// Forces Anthropic to ask which account is being granted.
  ///
  /// Without it the browser's existing session decides silently, so a user adding their
  /// second account gets a second grant on their first one and the app shows the same
  /// numbers twice under two names.
  static let authorizePrompt = "login"
  /// What lets an OAuth token, and not an API key, call the API: the profile GET sends it, and
  /// so does the usage request, which `providers/claude/request.swift` holds.
  static let oauthBetaHeader = "oauth-2025-04-20"
  static let redirectURITemplate = "http://localhost:%d/callback"
  static let loginDeadline: Duration = .seconds(600)
  static let callbackRequestMaxBytes: Int = 16 * 1024
}
