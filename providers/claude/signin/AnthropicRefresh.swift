import Foundation
import QotaFolioModel

/// Claude's refresh: a JSON POST to the `token` address with the app's client id and the refresh token, and an
/// answer that always carries a new pair and how many seconds the new access token lasts.
nonisolated struct AnthropicRefresh: GrantRefreshing {
  let provider = AnthropicWire.provider.app

  func request(refreshing refreshToken: SecretString) -> URLRequest {
    var request = URLRequest(url: AnthropicWire.token.url)
    request.httpMethod = AnthropicWire.token.method
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    refreshToken.withUnsafeRawValue { token in
      let body = "{\"client_id\":\(Self.jsonString(AnthropicWire.clientID)),"
        + "\"grant_type\":\"refresh_token\","
        + "\"refresh_token\":\(Self.jsonString(token))}"
      request.httpBody = Data(body.utf8)
    }
    return request
  }

  /// A refused grant is `invalid_grant`. Any other refusal, and any answer that does not carry both tokens and a
  /// lifetime, is one to try again. A refusal carries what the answer said.
  func read(status: Int, body: Data, receivedAt: Date) throws(TokenRefreshError) -> OAuthTokenRefreshDelta {
    guard (200...299).contains(status) else {
      let refusal = OAuthRefusal(body: body)
      if let refusal, refusal.isError("invalid_grant") { throw .permanent(refusal) }
      throw .transient(refusal)
    }
    guard let response = try? JSONDecoder().decode(AnthropicTokenResponseDTO.self, from: body),
          let accessToken = response.accessToken, !accessToken.isEmpty,
          let refreshToken = response.refreshToken, !refreshToken.isEmpty,
          let expiresIn = response.expiresIn, expiresIn.isFinite, expiresIn > 0 else {
      throw .transient(nil)
    }
    return OAuthTokenRefreshDelta(
      accessToken: accessToken,
      refreshToken: refreshToken,
      expiresAt: receivedAt.addingTimeInterval(expiresIn),
      account: nil
    )
  }

  /// A JSON string literal of `value`, with the quote, the backslash and the control characters escaped.
  private static func jsonString(_ value: String) -> String {
    let hexadecimal = Array("0123456789ABCDEF".utf8)
    var output: [UInt8] = [UInt8(ascii: "\"")]
    for scalar in value.unicodeScalars {
      switch scalar.value {
      case 0x22:
        output.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "\"")])
      case 0x5c:
        output.append(contentsOf: [UInt8(ascii: "\\"), UInt8(ascii: "\\")])
      case 0x00...0x1f:
        output.append(contentsOf: [
          UInt8(ascii: "\\"), UInt8(ascii: "u"), UInt8(ascii: "0"), UInt8(ascii: "0"),
          hexadecimal[Int(scalar.value >> 4)], hexadecimal[Int(scalar.value & 0x0f)],
        ])
      default:
        output.append(contentsOf: String(scalar).utf8)
      }
    }
    output.append(UInt8(ascii: "\""))
    return String(decoding: output, as: UTF8.self)
  }
}
