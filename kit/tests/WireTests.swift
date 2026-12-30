import Foundation
import Kit
import Testing

/// One value of a provider's answer, as `JSONSerialization` hands it, written by hand.
@Suite("A value of a provider's answer")
struct WireTests {
    /// The value of the field `a` in the JSON.
    private func value(_ json: String) throws -> Any? {
        (try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])?["a"]
    }

    /// 9007199254740992 is 2^53, and 9223372036854775808 is 2^63, where a whole number stops the app if it is made an `Int`.
    @Test("A number is read as a number and as its text, and one of 2^53 or more is none", arguments: [
        (#"{"a":5}"#, 5), (#"{"a":"5"}"#, 5), (#"{"a":-2.5}"#, -2.5), (#"{"a":9007199254740991}"#, 9_007_199_254_740_991),
        (#"{"a":9007199254740992}"#, nil), (#"{"a":-9007199254740992}"#, nil), (#"{"a":9223372036854775808}"#, nil),
        (#"{"a":"9223372036854775808"}"#, nil), (#"{"a":1e300}"#, nil), (#"{"a":"inf"}"#, nil), (#"{"a":true}"#, nil), ("{}", nil),
    ] as [(String, Double?)])
    func number(_ json: String, _ expected: Double?) throws {
        #expect(Wire.number(try value(json)) == expected)
    }

    /// 2033-05-18 03:33:20 UTC is 2,000,000,000 seconds after 1970 began. `ISO8601DateFormatter` keeps a fraction to the
    /// thousandth.
    @Test("A time is read with a fraction of a second and without, in any offset, and nothing else is a time", arguments: [
        ("2033-05-18T03:33:20Z", 2_000_000_000), ("2033-05-18T03:33:20+00:00", 2_000_000_000), ("2033-05-18T05:33:20+02:00", 2_000_000_000),
        ("2033-05-18T03:33:20.5Z", 2_000_000_000.5), ("2033-05-18T03:33:20.500000+00:00", 2_000_000_000.5), (" 2033-05-18T03:33:20Z\n", 2_000_000_000),
        ("2033-05-18", nil), ("2000000000", nil), ("soon", nil), ("", nil),
    ] as [(String, Double?)])
    func date(_ text: String, _ expected: Double?) {
        #expect(Wire.date(text)?.timeIntervalSince1970 == expected)
    }

    @Test("A time that is not a text is none")
    func notAText() {
        #expect(Wire.date(2_000_000_000) == nil && Wire.date(NSNull()) == nil && Wire.date(nil) == nil)
    }
}
