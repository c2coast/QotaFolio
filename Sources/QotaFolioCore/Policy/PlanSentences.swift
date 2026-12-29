import Foundation

/// **The account's own numbers.** The line an opened card shows under its rows: the extra usage
/// spent against its monthly cap, or the prepaid credits, or neither.
public nonisolated enum PlanSentences {
    /// "Extra usage £12.40 of £150.00 this month"
    public static func extraUsage(_ extra: ExtraUsage, limit: Double, style: SentenceStyle) -> String {
        "Extra usage \(PanelWords.money(extra.usedCredits, currency: extra.currency, style: style)) of \(PanelWords.money(limit, currency: extra.currency, style: style)) this month"
    }

    /// "796 credits ($31.84)" or "796 credits"
    public static func credits(_ credits: UsageCredits, style: SentenceStyle) -> String {
        guard let dollars = credits.dollars else {
            return "\(credits.count.formatted()) credits"
        }
        return "\(credits.count.formatted()) credits (\(PanelWords.money(dollars, currency: "USD", style: style)))"
    }

    public static func noExtraUsage() -> String {
        "No extra usage"
    }
}
