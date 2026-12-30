import Foundation
@testable import QotaFolioKit
import Testing

/// One field of a sign-in's answer, written by hand in each JSON type a server could send it in. No provider publishes a
/// schema, so no value of a field may stop the app.
@Suite("A field of a sign-in's answer")
struct WireValueTests {
    /// The field `a`, read in each way a sign-in reads one.
    private struct Field: Decodable {
        let number: Double?
        let string: String?
        let secret: SecretString?
        let date: Date?

        enum Key: String, CodingKey { case a }

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            number = WireValue.number(.a, from: values)
            string = WireValue.string(.a, from: values)
            secret = WireValue.secret(.a, from: values)
            date = WireValue.date(.a, from: values)
        }
    }

    private func field(_ json: String) throws -> Field {
        try JSONDecoder().decode(Field.self, from: Data(json.utf8))
    }

    @Test("A number is read as a number and as its text, and one too large to count is none", arguments: [
        (#"{"a":5}"#, 5), (#"{"a":"5"}"#, 5), (#"{"a":" 5 "}"#, 5), (#"{"a":2.5}"#, 2.5),
        (#"{"a":9007199254740991}"#, 9_007_199_254_740_991),
        (#"{"a":9223372036854775808}"#, nil), (#"{"a":"9223372036854775808"}"#, nil), (#"{"a":1e300}"#, nil), (#"{"a":1e999}"#, nil),
        (#"{"a":"five"}"#, nil), (#"{"a":"nan"}"#, nil), (#"{"a":true}"#, nil), (#"{"a":null}"#, nil), (#"{"a":[5]}"#, nil), ("{}", nil),
    ] as [(String, Double?)])
    func number(_ json: String, _ expected: Double?) throws {
        #expect(try field(json).number == expected)
    }

    /// 9223372036854775808 is 2^63, the first whole number an `Int64` has no room for.
    @Test("A text that comes as a number is every figure of it, past 2^63 too", arguments: [
        (#"{"a":"ABCD-EFGH"}"#, "ABCD-EFGH"), (#"{"a":"5"}"#, "5"), (#"{"a":12345678}"#, "12345678"), (#"{"a":1.5}"#, "1.5"),
        (#"{"a":9223372036854775807}"#, "9223372036854775807"), (#"{"a":9223372036854775808}"#, "9223372036854775808"),
        (#"{"a":12345678901234567890123456789012345678}"#, "12345678901234567890123456789012345678"),
        (#"{"a":123456789012345678901234567890123456789}"#, nil), (#"{"a":1e300}"#, nil), (#"{"a":true}"#, nil), (#"{"a":null}"#, nil),
        ("{}", nil),
    ] as [(String, String?)])
    func text(_ json: String, _ expected: String?) throws {
        #expect(try field(json).string == expected)
    }

    @Test("A secret that comes as a whole number is every figure of it, and one with a fraction is none", arguments: [
        (#"{"a":"code-1"}"#, "code-1"), (#"{"a":9223372036854775808}"#, "9223372036854775808"), (#"{"a":1.5}"#, nil),
        (#"{"a":1e300}"#, nil), (#"{"a":null}"#, nil), ("{}", nil),
    ] as [(String, String?)])
    func secret(_ json: String, _ expected: String?) throws {
        #expect(try field(json).secret == expected.map(SecretString.init))
    }

    /// 2033-05-18 03:33:20 UTC is 2,000,000,000 seconds after 1970 began.
    @Test("A time is read in the spellings of Kit's Wire, and a number is no time", arguments: [
        (#"{"a":"2033-05-18T03:33:20Z"}"#, 2_000_000_000), (#"{"a":"2033-05-18T03:33:20.500000+00:00"}"#, 2_000_000_000.5),
        (#"{"a":2000000000}"#, nil), (#"{"a":null}"#, nil), ("{}", nil),
    ] as [(String, Double?)])
    func date(_ json: String, _ expected: Double?) throws {
        #expect(try field(json).date?.timeIntervalSince1970 == expected)
    }
}
