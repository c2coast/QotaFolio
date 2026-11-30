import Foundation
import Kit

/// Codex's answer to `GET /backend-api/wham/usage`, the address the Codex CLI asks, read into Kit's
/// sent reading.
///
/// The account's own limits are the two slots of `rate_limit`; each extra limit, such as a fast model's,
/// is an entry of `additional_rate_limits` with two slots of its own. A slot says how long it runs in
/// `limit_window_seconds`, and that length alone says which limit it is: OpenAI moves the surviving
/// window into the primary slot when it switches a limit off, so the slot says nothing. The answer's
/// other objects, such as `spend_control`, are not read. The Recorder keeps the answer whole.
public enum Codex {
    /// The reading of one answer, true at the moment the caller names, each limit in the order sent.
    ///
    /// The account's own limits are the session, the week, or a limit of the length sent. An extra limit
    /// is of a kind the app does not know, so it is kept under the provider's label, `limit_name`, or
    /// else its kind word, `metered_feature`, made readable, and it has no verdict. A slot with no
    /// amount, or with no length or one no window has, under a second or over a year, is not a limit the
    /// answer states, so it is left out, never read as zero.
    /// An answer that is not JSON, or that holds no limit and no credits, fails with its bytes.
    public static func parse(_ answer: Data, of account: AccountID, at moment: Date) throws(ParseFailure) -> SentReading {
        guard let top = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any] else {
            throw ParseFailure(answer, "the answer is not a JSON object")
        }
        var limits = slots(top["rate_limit"]) { Limit.Kind(model: nil, period: $0) }
        for case let extra as [String: Any] in top["additional_rate_limits"] as? [Any] ?? [] {
            guard let label = text(extra["limit_name"]) ?? text(extra["metered_feature"]).flatMap(readable) else { continue }
            limits += slots(extra["rate_limit"]) { Limit.Kind(label: label, period: $0) }
        }
        let prepaid = credits(top["credits"])
        guard !limits.isEmpty || prepaid != nil else {
            throw ParseFailure(answer, "the answer holds no limit and no credits")
        }
        return SentReading(account: account, at: moment, limits: limits, plan: plan(top["plan_type"]), credits: prepaid)
    }

    /// The limits of a `rate_limit` object's two slots, in slot order, each of the kind its length makes.
    private static func slots(_ value: Any?, _ kind: (Limit.Period) -> Limit.Kind) -> [SentReading.Limit] {
        guard let rateLimit = value as? [String: Any] else { return [] }
        return ["primary_window", "secondary_window"].compactMap { key in
            guard let slot = rateLimit[key] as? [String: Any], let used = number(slot["used_percent"]), used >= 0,
                  let seconds = number(slot["limit_window_seconds"]), (1...31_622_400).contains(seconds) else { return nil }
            return SentReading.Limit(kind: kind(period(seconds)), used: used,
                                     resets: number(slot["reset_at"]).map(Date.init(timeIntervalSince1970:)))
        }
    }

    /// Five hours and a week, each to within five percent, are the session and the week. Any other
    /// length is kept as sent.
    private static func period(_ seconds: Double) -> Limit.Period {
        if (17_100...18_900).contains(seconds) { return .session }
        if (574_560...635_040).contains(seconds) { return .week }
        return .other(seconds: seconds)
    }

    /// The plan as OpenAI's own clients print it: "prolite" is "Pro 5x" and "pro" is "Pro 20x".
    private static func plan(_ value: Any?) -> String? {
        guard let word = text(value) else { return nil }
        return switch word.lowercased() {
        case "prolite": "Pro 5x"
        case "pro": "Pro 20x"
        default: word.prefix(1).uppercased() + word.dropFirst()
        }
    }

    /// Flex credits, floored before they are priced, at four cents each, as the Codex CLI prints them.
    /// A negative balance is none. A balance not sent is absent, never zero.
    private static func credits(_ value: Any?) -> SentReading.Credits? {
        guard let balance = number((value as? [String: Any])?["balance"]) else { return nil }
        let count = Int(max(0, balance.rounded(.down)))
        return SentReading.Credits(count: count, dollars: Double(count) * 0.04)
    }

    /// A finite number, sent as a number or as the text of one. A JSON true or false is no number.
    private static func number(_ value: Any?) -> Double? {
        let number: Double? = switch value {
        case let n as NSNumber where CFGetTypeID(n) != CFBooleanGetTypeID(): n.doubleValue
        case let s as String: Double(s.trimmingCharacters(in: .whitespaces))
        default: nil
        }
        return number.flatMap { $0.isFinite ? $0 : nil }
    }

    /// A string with something in it, trimmed.
    private static func text(_ value: Any?) -> String? {
        guard let s = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }

    /// A kind word as a person reads it: `gpt_lark` is "Gpt lark".
    private static func readable(_ word: String) -> String? {
        let words = word.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
        guard let first = words.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst().map(String.init)).joined(separator: " ")
    }
}
