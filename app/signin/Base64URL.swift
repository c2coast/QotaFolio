import Foundation

/// Base64 in the alphabet of RFC 4648's section 5: `-` for `+`, `_` for `/`, and no `=` at the end. Claude's flow encodes
/// the bytes of its request with it, and a ChatGPT token's claims are decoded from it.
nonisolated enum Base64URL {
  static func encode(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  /// The bytes, or nil for a text that spells none.
  static func decode(_ text: String) -> Data? {
    var padded = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
    if padded.count % 4 != 0 { padded += String(repeating: "=", count: 4 - padded.count % 4) }
    return Data(base64Encoded: padded)
  }
}
