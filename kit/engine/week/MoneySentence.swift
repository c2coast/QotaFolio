import Foundation

extension SentReading {
    /// The account's own money in one sentence, spelled for the person's locale: "Extra usage £12.40 of
    /// £150.00 this month" while extra usage is on and has a monthly limit, else the prepaid credits,
    /// "796 credits ($31.84)", else "No extra usage".
    func moneySentence(in locale: Locale) -> String {
        if let extraUsage, extraUsage.isEnabled, let limit = extraUsage.monthlyLimit {
            // A provider that names no currency counts in dollars.
            let currency = extraUsage.currency ?? "USD"
            return "Extra usage \(money(extraUsage.usedCredits, currency, locale)) of \(money(limit, currency, locale)) this month"
        }
        if let credits, credits.count > 0 {
            let count = "\(credits.count.formatted(.number.locale(locale))) credits"
            return count + (credits.dollars.map { " (\(money($0, "USD", locale)))" } ?? "")
        }
        return "No extra usage"
    }
}

private func money(_ amount: Double, _ currency: String, _ locale: Locale) -> String {
    amount.formatted(.currency(code: currency).locale(locale))
}
