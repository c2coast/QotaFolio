import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// A `Retry-After` header, written by hand in each spelling that HTTP allows, and past what a clock can count.
@Suite("How long a provider says to wait")
struct RetryAfterTests {
    /// Wed 18 May 2033 03:33:20 UTC.
    static let now = Date(timeIntervalSince1970: 2_000_000_000)

    /// A year is 366 days here, 31,622,400 seconds.
    @Test("The wait is the header's, a year at the most, and a header that says none gives none", arguments: [
        ("120", .seconds(120)), (" 0 ", .zero), ("Wed, 18 May 2033 03:35:20 GMT", .seconds(120)), ("Wed, 18 May 2033 03:30:00 GMT", .zero),
        ("9223372036854775807", .seconds(31_622_400)), ("99999999999999999999", .seconds(31_622_400)),
        ("Wed, 18 May 9999 03:35:20 GMT", .seconds(31_622_400)),
        ("soon", nil), ("-5", nil), ("", nil), (nil, nil),
    ] as [(String?, Duration?)])
    func wait(_ header: String?, _ expected: Duration?) {
        #expect(RetryAfter.parse(header, now: Self.now) == expected)
    }
}
