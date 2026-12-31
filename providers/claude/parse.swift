import Foundation
import Kit

/// Claude's answer to `GET /api/oauth/usage`, read into Kit's sent reading.
///
/// The endpoint is undocumented and unversioned. Its limits are the rows of `limits[]`, each with a
/// `kind`, a `group` that says how long it runs, a percent, a reset and a severity. The top-level
/// windows such as `seven_day` are an older spelling of the same limits, which Anthropic answers
/// null or with a copy of a row of `limits[]`, so they are not read. `spend`, `seven_day_breakdown`
/// and `weekly_scoped_shares` are not limits. The Recorder keeps the answer, all but the email
/// addresses in it, so they are not lost.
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

    /// The amount is `percent`, a whole number. Where that is 99 or more and `percent_precise`, the same amount in
    /// tenths, is 100 or more, the limit is used up and the amount is at least 100, because the whole number can stand
    /// at 99 while the tenths say 100.0. The tenths are read for nothing else here. They mostly lie a little below the
    /// whole number, so taking them would move nearly every reading.
    ///
    /// Below 99 the tenths raise nothing. On a real record the two are never more than a point apart, so this loses
    /// nothing. But the endpoint is undocumented: without that floor, tenths sent on a larger scale, such as 3400 for
    /// 34, would read almost any limit as used up. Tenths with no `percent` are no amount. The Recorder's overlay of the
    /// tenths, `SentReading.with` in `app/recorder/Work.swift`, has a guard of its own: it takes a limit's tenths only
    /// within 1 of the reading's percent. A reading raised to 100 here moves what that is measured from. Beside a whole
    /// 99, tenths above 100.0 and up to 101.0 would be dropped against the 99 and are taken against the 100, and above
    /// 101.0 they are dropped against either. On a real record the largest tenths is 100.0, so nothing moves.
    ///
    /// A real record does not show whether a week at 99 with tenths of 100.0 is closed. One stood so for 146 minutes
    /// with nothing else in the answers changing, and then `percent` said 100. On that record `percent` says 99 beside
    /// tenths of 99.1 to 99.9 in 575 rows and 100 in one, so the provider seems to hold the whole number at 99 until
    /// the limit closes. The rule calls such a week used up either way: tenths of 100.0 leave at most a tenth of a
    /// percent, so if the provider still holds the limit open the card says spent slightly early, where 99 said that a
    /// whole percent was left.
    private static func limit(_ row: [String: Any]) -> SentReading.Limit? {
        guard let percent = Wire.number(row["percent"]), percent >= 0, let kind = kind(row) else { return nil }
        let isUsedUp = percent >= 99 && (Wire.number(row["percent_precise"]) ?? 0) >= 100
        return SentReading.Limit(kind: kind, used: isUsedUp ? max(percent, 100) : percent, resets: Wire.date(row["resets_at"]),
                                 severity: Wire.text(row["severity"]).flatMap(SentReading.Severity.init(rawValue:)))
    }

    /// Absent for a row that names nothing, no kind word and no model, and for a row on all models.
    private static func kind(_ row: [String: Any]) -> Limit.Kind? {
        let scope = (row["scope"] as? [String: Any])?["model"] as? [String: Any]
        let model = Wire.text(scope?["display_name"])
        let word = Wire.text(row["kind"])
        switch (word, model) {
        case ("session"?, _): return Limit.Kind(model: nil, period: .session)
        case ("weekly_all"?, _): return .week
        // Any other row whose model is all models, by its id or its name, is the week under another
        // name, and a second row of it would say there are two limits where there is one.
        case _ where [scope?["id"], scope?["display_name"]].contains(where: { Wire.text($0).map(isAllModels) == true }): return nil
        case ("weekly_scoped"?, let model?): return .modelWeek(model)
        default:
            // Anthropic groups every limit as a session or a week. A row of another group is filed as a
            // week, which the words say by its label alone, so they claim no length it did not send.
            guard let label = model ?? word.flatMap(Wire.readable) else { return nil }
            return Limit.Kind(label: label, period: Wire.text(row["group"]) == "session" ? .session : .week)
        }
    }

    /// Spend past the plan, against a monthly cap. The amounts come in the currency's smallest unit,
    /// `decimal_places` to the unit, and a cap of zero is no cap.
    private static func extraUsage(_ value: Any?) -> SentReading.ExtraUsage? {
        guard let extra = value as? [String: Any], let used = Wire.number(extra["used_credits"]) else { return nil }
        let unit = pow(10, Wire.number(extra["decimal_places"]) ?? 2)
        return SentReading.ExtraUsage(
            isEnabled: extra["is_enabled"] as? Bool ?? false,
            monthlyLimit: Wire.number(extra["monthly_limit"]).flatMap { $0 > 0 ? $0 / unit : nil },
            usedCredits: used / unit, utilization: Wire.number(extra["utilization"]), currency: Wire.text(extra["currency"]))
    }

    /// Whether a model's id or name says all models: "All models", or one that ends so, such as
    /// `claude-all-models`, word by word and in any case.
    private static func isAllModels(_ name: String) -> Bool {
        name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).suffix(2) == ["all", "models"]
    }
}
