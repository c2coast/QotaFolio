import Foundation

/// How long a provider says to wait before the next request: its `Retry-After`, a number of seconds or a date. A wait over
/// a year is read as a year, so no number a server sends is too large to count a second at a time.
public nonisolated enum RetryAfter {
  private static let longest: Int64 = 366 * 86_400

  public static func parse(_ headerValue: String?, now: Date) -> Duration? {
    guard let raw = headerValue?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else {
      return nil
    }

    if raw.allSatisfy(\.isASCII), raw.allSatisfy({ $0.isNumber }) {
      return .seconds(min(Int64(raw) ?? longest, longest))
    }

    guard let date = parseHTTPDate(raw) else { return nil }
    return .seconds(min(max(0, date.timeIntervalSince(now)), Double(longest)))
  }

  private static func parseHTTPDate(_ value: String) -> Date? {
    let formats = [
      "EEE, dd MMM yyyy HH:mm:ss zzz",
      "EEEE, dd-MMM-yy HH:mm:ss zzz",
      "EEE MMM d HH:mm:ss yyyy",
    ]

    for format in formats {
      let formatter = DateFormatter()
      formatter.locale = Locale(identifier: "en_US_POSIX")
      formatter.timeZone = TimeZone(identifier: "GMT")
      formatter.dateFormat = format
      if let date = formatter.date(from: value) {
        return date
      }
    }
    return nil
  }
}
