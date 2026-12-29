import Foundation

/// What `qota usage` prints, and `qota status` and `qota` alone, which are the same command: every account
/// the person sees, in the panel's order, for a reader with no panel in front of it. That is an agent that
/// plans its work by what each account has left, or a person in Terminal.
///
/// Each limit's line is the row's own sentence from `AccountNow`, and a failed asking its own
/// sentence, as the panel says them. What this adds is what such a reader cannot guess: the moment, its
/// date and its zone, how many accounts there are, what a percent counts, how old each account's reading
/// is, and that a verdict is a forecast.
///
/// Given the week of the session that asks, it says which account the session runs on: the heading of the one
/// account that week matches reads "this session's account". With no week, or with none or two accounts
/// matching, the text is the same as without it. The match runs among the hidden accounts too, which are not
/// listed: a hidden account that shares the week makes the session's account unknown, and a hidden account that
/// alone matches is no account that is shown.
public enum UsageText {
    public static func text(
        _ accounts: [Account], readings: [[SentReading]], askings: [Asking], words: TimeWords, sessionWeek: SessionWeek? = nil,
        hidden: [Account] = []
    ) -> String {
        let made = "QotaFolio usage at \(words.date(words.now)) (\(words.calendar.timeZone.identifier))."
        guard !accounts.isEmpty else {
            return made + " No accounts to show: none has been added, or every one is hidden in QotaFolio's Settings."
        }
        var lines = [made + " \(accounts.count) \(accounts.count == 1 ? "account" : "accounts")."
                     + " Each percent is the share of that limit already used.", ""]
        let theirs = sessionWeek.flatMap { week in
            SessionAccounts.account(on: week, among: accounts + hidden, newest: readings.compactMap { $0.last { $0.at <= words.now }?.reading })
        }
        for account in accounts {
            let own = readings.first { $0.first?.account == account.id } ?? []
            lines += said(account, own, askings.first { $0.account == account.id }, words: words, isSessions: account == theirs) + [""]
        }
        lines.append(howToRead)
        return lines.joined(separator: "\n")
    }

    static func said(_ account: Account, _ readings: [SentReading], _ asked: Asking?, words: TimeWords, isSessions: Bool = false) -> [String] {
        let newest = readings.last { $0.at <= words.now }
        let now = AccountNow(account, readings: readings, asked: asked, words: words)
        let troubles = troubles(now), notes = troubles.isEmpty ? now.sentences : troubles
        return [heading(account, newest, words: words, isSessions: isSessions)] + ((now.reading?.rows ?? []).map(\.spoken) + notes).map { "  " + $0 }
    }

    /// "Attilus (Claude), this session's account, read 5 min ago".
    static func heading(_ account: Account, _ newest: SentReading?, words: TimeWords, isSessions: Bool) -> String {
        var heading = account.name + " (" + account.provider.product
        if let plan = newest?.plan, !plan.isEmpty { heading += " · " + plan }
        return heading + ")" + (isSessions ? ", this session's account" : "") + ", " + (newest.map { "read " + age(words.now.timeIntervalSince($0.at)) } ?? "never read")
    }

    /// Why the account's numbers may stand still: its newest asking brought no reading, or its sign-in is lost.
    ///
    /// The card says a lost sign-in beside the button that mends it, "Needs sign-in." A reader of the text has no
    /// button, so the text says it whole, and beside every failure whose own sentence does not say it.
    static func troubles(_ now: AccountNow) -> [String] {
        switch now.standing {
        case .read, .waiting, .noLimit: []
        case .failed(let failed): [failed.sentence]
        case .needsSignIn(let failed):
            (failed.map { [$0.sentence] } ?? []) + (failed?.reason == .needsSignIn ? [] : ["The account needs a new sign-in."])
        }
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

    /// What a reader with no panel cannot guess: that a verdict is a forecast, and what a model's row and a session count.
    static let howToRead = "\"Runs out around\" and \"lasts with about N% left\" are forecasts at the account's present pace:"
        + " when the limit would be used up, or how much of it would still be left when it resets. They move when the pace does."
        + " A row named for a model, such as Fable, counts that model's use alone, and a session is the provider's short"
        + " window of a few hours."
}
