import Foundation

/// How the app names itself to a provider.
public nonisolated enum ProductUserAgent {
  /// The app's own name and version as one product token, `QotaFolio/1.4.0`. Absent for a version a
  /// header cannot carry: an empty one, or one with a byte that is not a letter, a digit, `.`, `-` or `+`.
  public static func product(appVersion: String) -> String? {
    guard !appVersion.isEmpty else { return nil }
    guard appVersion.utf8.allSatisfy(isAllowedVersionByte) else { return nil }
    return "QotaFolio/\(appVersion)"
  }

  /// The User-Agent of the profile GET: the product token, on macOS.
  public static func value(appVersion: String) -> String? {
    product(appVersion: appVersion).map { "\($0) (macOS)" }
  }

  private static func isAllowedVersionByte(_ byte: UInt8) -> Bool {
    switch byte {
    case 45, 43, 46, 48...57, 65...90, 97...122:
      true
    default:
      false
    }
  }
}
