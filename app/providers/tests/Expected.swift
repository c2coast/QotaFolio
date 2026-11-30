import Foundation
import Kit

/// What a fixture's `<name>.reading.json` says, written by hand from the raw answer beside it. A key
/// that is absent is a value that is absent. `why` says in words what the fixture shows.
///
/// - `status`: the status the answer came with, 200 when absent.
/// - `refused`: the word for what the status says before any parse, such as `unauthorized`.
/// - `fails`: the reason the parser gives for an answer it cannot read.
/// - Otherwise the reading: `limits`, each with `model` or `label` or neither, its `period` ("week",
///   "session" or a number of seconds), `used`, `resets` in ISO 8601 and `severity`, each kind once;
///   then `plan`, `extraUsage` and `credits`.
struct Expected: Decodable {
    let status: Int?
    let refused: String?
    let fails: String?
    let limits: [Limit]?
    let plan: String?
    let extraUsage: ExtraUsage?
    let credits: Credits?

    struct Limit: Decodable {
        let model: String?
        let label: String?
        let period: Period
        let used: Double
        let resets: String?
        let severity: String?
    }

    struct Period: Decodable {
        let period: Kit.Limit.Period

        init(from decoder: any Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let seconds = try? value.decode(Double.self) {
                period = .other(seconds: seconds)
            } else {
                switch try value.decode(String.self) {
                case "week": period = .week
                case "session": period = .session
                case let word: throw DecodingError.dataCorruptedError(in: value, debugDescription: "\(word) is no period")
                }
            }
        }
    }

    struct ExtraUsage: Decodable {
        let isEnabled: Bool
        let monthlyLimit: Double?
        let usedCredits: Double
        let utilization: Double?
        let currency: String?
    }

    struct Credits: Decodable {
        let count: Int
        let dollars: Double?
    }

    struct Unreadable: Error, CustomStringConvertible {
        let description: String
    }

    /// The reading the answer must give, of the account and at the moment the test names.
    func reading(of account: AccountID, at moment: Date) throws -> SentReading {
        guard let limits else { throw Unreadable(description: "it says neither a reading, a failure nor a refusal") }
        let kinds = limits.map { [$0.model, $0.label, "\($0.period.period)"] }
        guard Set(kinds).count == kinds.count else {
            throw Unreadable(description: "it lists one kind of limit twice, and a reading holds one limit of a kind")
        }
        return SentReading(account: account, at: moment, limits: try limits.map { limit in
            let scope: Kit.Limit.Scope = switch (limit.model, limit.label) {
            case (let model?, nil): .model(model)
            case (nil, let label?): .labelled(label)
            case (nil, nil): .everyModel
            case (_?, _?): throw Unreadable(description: "a limit has both a model and a label")
            }
            return SentReading.Limit(kind: Kit.Limit.Kind(scope: scope, period: limit.period.period), used: limit.used,
                                     resets: try limit.resets.map(Self.time), severity: try limit.severity.map(Self.severity))
        }, plan: plan,
        extraUsage: extraUsage.map { .init(isEnabled: $0.isEnabled, monthlyLimit: $0.monthlyLimit, usedCredits: $0.usedCredits, utilization: $0.utilization, currency: $0.currency) },
        credits: credits.map { .init(count: $0.count, dollars: $0.dollars) })
    }

    static func severity(_ word: String) throws -> SentReading.Severity {
        guard let severity = SentReading.Severity(rawValue: word) else { throw Unreadable(description: "\(word) is no severity") }
        return severity
    }

    static func time(_ text: String) throws -> Date {
        let fractional = ISO8601DateFormatter(), plain = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain.formatOptions = [.withInternetDateTime]
        guard let date = fractional.date(from: text) ?? plain.date(from: text) else { throw Unreadable(description: "\(text) is no time") }
        return date
    }
}
