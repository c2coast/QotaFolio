import Foundation
import Kit

/// Claude's answer to `GET /api/oauth/usage`, read into Kit's sent reading.
///
/// The endpoint is undocumented and unversioned. Its limits are the rows of `limits[]`, each with a
/// `kind`, a `group` that says how long it runs, a percent, a reset and a severity. The top-level
/// windows such as `seven_day` are an older spelling of the same limits, which Anthropic answers
/// null or with a copy of a row of `limits[]`, so they are not read. `spend`, `seven_day_breakdown`
/// and `weekly_scoped_shares` are not limits. The Recorder keeps the answer whole, so none of it is lost.
public enum Claude {
    /// The reading of one answer, true at the moment the caller names, each limit in the order sent.
    ///
    /// A row is classified by its `kind`, never by a name. The three kinds the app knows are the
    /// session, the week, and a model's week, which names its model. Every other row is kept under the
    /// provider's own label: the name it sends for the row's model, or else its kind word made
    /// readable. A row on all models, besides the session and the week, is the week under another name,
    /// so it is left out. A row with no amount is not a limit the answer states, so it is left out, never
    /// read as zero. An answer that is not JSON, or that holds no limit, fails with its bytes.
    public static func parse(_ answer: Data, of account: AccountID, at moment: Date) throws(ParseFailure) -> SentReading {
        guard let top = (try? JSONSerialization.jsonObject(with: answer)) as? [String: Any] else {
            throw ParseFailure(answer, "the answer is not a JSON object")
        }
        let rows = (top["limits"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        let limits = rows.compactMap(limit)
        guard !limits.isEmpty else {
            throw ParseFailure(answer, rows.isEmpty ? "the answer holds no limit" : "no limit of the answer has an amount")
        }
        return SentReading(account: account, at: moment, limits: limits, extraUsage: extraUsage(top["extra_usage"]))
    }

    private static func limit(_ row: [String: Any]) -> SentReading.Limit? {
        guard let used = number(row["percent"]), used >= 0, let kind = kind(row) else { return nil }
        return SentReading.Limit(kind: kind, used: used, resets: date(row["resets_at"]),
                                 severity: text(row["severity"]).flatMap(SentReading.Severity.init(rawValue:)))
    }

    /// Absent for a row that names nothing, no kind word and no model, and for a row on all models.
    private static func kind(_ row: [String: Any]) -> Limit.Kind? {
        let scope = (row["scope"] as? [String: Any])?["model"] as? [String: Any]
        let model = text(scope?["display_name"])
        let word = text(row["kind"])
        switch (word, model) {
        case ("session"?, _): return Limit.Kind(model: nil, period: .session)
        case ("weekly_all"?, _): return .week
        // Any other row whose model is all models, by its id or its name, is the week under another
        // name, and a second row of it would say there are two limits where there is one.
        case _ where [scope?["id"], scope?["display_name"]].contains(where: { text($0).map(isAllModels) == true }): return nil
        case ("weekly_scoped"?, let model?): return .modelWeek(model)
        default:
            // Anthropic groups every limit as a session or a week. A row of another group is filed as a
            // week, which the words say by its label alone, so they claim no length it did not send.
            guard let label = model ?? word.flatMap(readable) else { return nil }
            return Limit.Kind(label: label, period: text(row["group"]) == "session" ? .session : .week)
        }
    }

    /// Spend past the plan, against a monthly cap. The amounts come in the currency's smallest unit,
    /// `decimal_places` to the unit, and a cap of zero is no cap.
    private static func extraUsage(_ value: Any?) -> SentReading.ExtraUsage? {
        guard let extra = value as? [String: Any], let used = number(extra["used_credits"]) else { return nil }
        let unit = pow(10, number(extra["decimal_places"]) ?? 2)
        return SentReading.ExtraUsage(
            isEnabled: extra["is_enabled"] as? Bool ?? false,
            monthlyLimit: number(extra["monthly_limit"]).flatMap { $0 > 0 ? $0 / unit : nil },
            usedCredits: used / unit, utilization: number(extra["utilization"]), currency: text(extra["currency"]))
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

    /// An ISO 8601 time, with fractional seconds, as Anthropic sends it, or without.
    private static func date(_ value: Any?) -> Date? {
        guard let s = text(value) else { return nil }
        let fractional = ISO8601DateFormatter(), plain = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        plain.formatOptions = [.withInternetDateTime]
        return fractional.date(from: s) ?? plain.date(from: s)
    }

    /// Whether a model's id or name says all models: "All models", or one that ends so, such as
    /// `claude-all-models`, word by word and in any case.
    private static func isAllModels(_ name: String) -> Bool {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).suffix(2) == ["all", "models"]
    }

    /// A kind word as a person reads it: `weekly_omelette` is "Weekly omelette".
    private static func readable(_ word: String) -> String? {
        let words = word.split(whereSeparator: { $0 == "_" || $0 == "-" || $0 == " " })
        guard let first = words.first else { return nil }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst().map(String.init)).joined(separator: " ")
    }
}
