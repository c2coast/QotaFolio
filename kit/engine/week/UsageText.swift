import Foundation

/// What `qota usage` prints: every account the person sees, in the panel's order, for an agent that
/// reads it cold and plans its work by what each account has left.
///
/// Each limit's line is the row's own sentence from `AccountNow`, and a failed asking its own
/// sentence, as the panel and `qota status` say them. What this adds is what a reader with no
/// panel in front of it cannot guess: the moment, its date and its zone, how many accounts there
/// are, what a percent counts, how old each account's reading is, and that a verdict is a forecast.
public enum UsageText {
    /// The text at `words.now`, from the accounts in their order, each account's readings in time
    /// order, and each one's newest asking.
    public static func text(_ accounts: [Account], readings: [[SentReading]], askings: [Asking], words: TimeWords) -> String {
        let made = "QotaFolio usage at \(words.date(words.now)) (\(words.calendar.timeZone.identifier))."
        guard !accounts.isEmpty else {
            return made + " No accounts to show: none has been added, or every one is hidden in QotaFolio's Settings."
        }
        var lines = [made + " \(accounts.count) \(accounts.count == 1 ? "account" : "accounts")."
                     + " Each percent is the share of that limit already used.", ""]
        for account in accounts {
            let own = readings.first { $0.first?.account == account.id } ?? []
            lines += said(account, own, askings.first { $0.account == account.id }, words: words) + [""]
        }
        lines.append(howToRead)
        return lines.joined(separator: "\n")
    }

    /// The account's heading, then its rows, then why the numbers are not new, when they are not.
    static func said(_ account: Account, _ readings: [SentReading], _ asked: Asking?, words: TimeWords) -> [String] {
        let newest = readings.last { $0.at <= words.now }
        let now = AccountNow(readings: readings.map(\.reading), asked: asked, words: words)
        var heading = account.name + " (" + account.provider.product
        if let plan = newest?.plan, !plan.isEmpty { heading += " · " + plan }
        heading += "), " + (newest.map { "read " + age(words.now.timeIntervalSince($0.at)) } ?? "never read")

        var lines = [heading] + (now?.rows ?? []).map { "  " + $0.spoken }
        if let failed = now?.failed {
            lines.append("  " + failed.sentence)
        } else if case .needsSignIn = account.status {
            lines.append("  The account needs a new sign-in.")
        } else if newest == nil {
            lines.append("  Waiting for the first reading.")
        } else if now == nil {
            lines.append("  The newest reading holds no limit.")
        }
        return lines
    }

    /// How long ago a reading was read: "just now", "38 min ago", "2 h 5 min ago", "3 d ago".
    static func age(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds)) / 60
        switch minutes {
        case 0: return "just now"
        case ..<60: return "\(minutes) min ago"
        case ..<1440: return "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") + " ago"
        default: return "\(minutes / 1440) d ago"
        }
    }

    /// How to read a verdict, the one thing on a row that is not what the provider sent, and what a row
    /// named for a model and a session count, which a reader with no panel in front of it was unsure of.
    /// A labelled limit named for a model is the provider's limit on that model, as a model's week is.
    static let howToRead = "\"Runs out around\" and \"lasts with about N% left\" are forecasts at the account's present pace:"
        + " when the limit would be used up, or how much of it would still be left when it resets. They move when the pace does."
        + " A row named for a model, such as Fable, counts that model's use alone, and a session is the provider's short"
        + " window of a few hours."
}
