import Foundation

/// Why a refresh gave no new tokens.
public nonisolated enum TokenRefreshError: Error, Sendable {
  /// The provider refused the sign-in. A new sign-in is the only way back.
  case permanent
  /// The provider did not answer now, or answered with what cannot be kept. The sign-in stays as it is.
  case transient
}

/// Only what a refresh answer carried. An absent refresh token or account means the answer left it out, and the vault
/// keeps what it has; an absent expiry means the answer did not say when the new access token runs out.
public nonisolated struct OAuthTokenRefreshDelta: Sendable, CustomStringConvertible {
  public let accessToken: SecretString
  public let refreshToken: SecretString?
  public let expiresAt: Date?
  public let account: SecretString?

  public init(accessToken: SecretString, refreshToken: SecretString?, expiresAt: Date?, account: SecretString?) {
    (self.accessToken, self.refreshToken, self.expiresAt, self.account) = (accessToken, refreshToken, expiresAt, account)
  }

  public var description: String { "<redacted OAuthTokenRefreshDelta>" } }

/// A provider's refresh, as its `signin/` gives it to the vault: the request that trades a refresh token for new
/// tokens, and the reading of the answer. Pure: the vault sends the request over the network it is handed, and
/// hands back the answer with the moment it came.
public nonisolated protocol GrantRefreshing: Sendable {
  var provider: AccountProvider { get }
  /// The refresh request, carrying this refresh token. It goes to an address the provider's `provider.json` names.
  func request(refreshing refreshToken: SecretString) -> URLRequest
  /// What the provider's answer says: the new tokens, with an expiry said at `receivedAt`, or why there are none.
  func read(status: Int, body: Data, receivedAt: Date) throws(TokenRefreshError) -> OAuthTokenRefreshDelta
}
