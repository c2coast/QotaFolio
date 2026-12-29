import Foundation
import QotaFolioModel

/// Codex's refresh: a form POST to the `token` address with the app's client id and the refresh token, and an
/// answer that may leave out the refresh token and the ID token, each of which then stays as it was. The access
/// token's own `exp` claim says when it runs out, and the ID token's claim names the account.
nonisolated struct OpenAIRefresh: GrantRefreshing {
  let provider = OpenAIWire.provider.app

  func request(refreshing refreshToken: SecretString) -> URLRequest {
    var request = URLRequest(url: OpenAIWire.token.url)
    request.httpMethod = OpenAIWire.token.method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    refreshToken.withUnsafeRawValue { token in
      let fields = [("grant_type", "refresh_token"), ("client_id", OpenAIWire.clientID), ("refresh_token", token)]
      request.httpBody = Data(fields.map { "\(Self.formEncode($0.0))=\(Self.formEncode($0.1))" }.joined(separator: "&").utf8)
    }
    return request
  }

  /// These four codes refuse the grant. Any other refusal, and any answer that cannot be kept, is one to try again. A
  /// refusal carries what the answer said.
  func read(status: Int, body: Data, receivedAt: Date) throws(TokenRefreshError) -> OAuthTokenRefreshDelta {
    guard body.count <= CREDENTIAL_POST_MAX_BYTES else { throw .transient(nil) }
    guard (200..<300).contains(status) else {
      let refusal = Self.refusal(body)
      let refused = ["invalid_grant", "refresh_token_expired", "refresh_token_invalidated", "refresh_token_reused"]
      if let refusal, refused.contains(where: refusal.isError) { throw .permanent(refusal) }
      throw .transient(refusal)
    }
    guard let dto = try? JSONDecoder().decode(OpenAITokenResponseDTO.self, from: body),
          case .value(let accessToken) = dto.accessToken, !accessToken.isEmpty else {
      throw .transient(nil)
    }
    let refreshToken: SecretString?
    switch dto.refreshToken {
    case .absentOrNull:
      refreshToken = nil
    case .value(let value) where !value.isEmpty:
      refreshToken = value
    case .value, .invalid:
      throw .transient(nil)
    }
    let account: SecretString?
    switch dto.idToken {
    case .absentOrNull:
      account = nil
    case .value(let idToken) where !idToken.isEmpty:
      guard let decoded = OpenAIIDTokenDecoder.accountID(idToken) else { throw .transient(nil) }
      account = decoded
    case .value, .invalid:
      throw .transient(nil)
    }
    return OAuthTokenRefreshDelta(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: OpenAIIDTokenDecoder.accessExpiry(accessToken),
      account: account
    )
  }

  /// What OpenAI said when it refused. It writes RFC 6749's flat `error`, as `{"error": "invalid_grant"}`, or its
  /// API's envelope, whose code and words are inside `error`:
  /// `{"error": {"message": "Your refresh token has already been used to generate a new access token. Please try
  /// signing in again.", "type": "invalid_request_error", "param": null, "code": "refresh_token_reused"}}`. Codex reads
  /// both, `error` as text or `error.code`, and `error_description` or `error.message` (openai/codex,
  /// `codex-rs/login/src/oauth/error.rs`), and so does this.
  static func refusal(_ body: Data) -> OAuthRefusal? {
    if let flat = OAuthRefusal(body: body) { return flat }
    guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
          let envelope = object["error"] as? [String: Any],
          let code = envelope["code"] as? String, !code.isEmpty else {
      return nil
    }
    let message = envelope["message"] as? String
    return OAuthRefusal(error: code, description: message?.isEmpty == false ? message : nil)
  }

  /// The refresh body's form encoding: letters, digits and `-._~` as they are, a space as `+`, and every other byte
  /// as `%` and two capital hex digits. It escapes `*` and keeps `~`, where the device requests keep `*` and escape
  /// `~`.
  private static func formEncode(_ value: String) -> String {
    let hexadecimal = Array("0123456789ABCDEF".utf8)
    var output = [UInt8]()
    for byte in value.utf8 {
      switch byte {
      case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
           UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"):
        output.append(byte)
      case UInt8(ascii: " "):
        output.append(UInt8(ascii: "+"))
      default:
        output.append(contentsOf: [UInt8(ascii: "%"), hexadecimal[Int(byte >> 4)], hexadecimal[Int(byte & 0x0f)]])
      }
    }
    return String(decoding: output, as: UTF8.self)
  }
}
