import Foundation

/// The accounts that an answer of the engine is said on: the visible Claude ones, the session's first and then in the
/// panel's order, each with what was last read of it and what a point there has lately taken.
public struct EstimateAccounts {
    let words: TimeWords
    let listed: [Account]
    /// The session's, when it is known. It can be a hidden one.
    private let theirs: Account?, isHidden: Bool
    private let newest: [SentReading], readings: [[SentReading]], askings: [Asking]
    private let prices: [AccountID: PointPrices]

    /// - `accounts`: the ones the person sees, in the panel's order. `hidden` ones are not listed.
    /// - `readings`: each account's, for what is left now. `record` says what a point of each has lately taken.
    public init(
        _ accounts: [Account], hidden: [Account], readings: [[SentReading]], askings: [Asking], record: WorkRecord, words: TimeWords, sessionWeek: SessionWeek?
    ) {
        (self.words, self.readings, self.askings) = (words, readings, askings)
        let shown = accounts.filter { $0.provider == .anthropic }, newest = readings.compactMap { $0.last { $0.at <= words.now } }
        let theirs = sessionWeek.flatMap { SessionAccounts.account(on: $0, among: accounts + hidden, newest: newest.map(\.reading)) }
        (self.newest, self.theirs, isHidden) = (newest, theirs, hidden.contains { $0 == theirs })
        listed = shown.filter { $0 == theirs } + shown.filter { $0 != theirs }
        prices = PointPrices.of((accounts + hidden).filter { $0.provider == .anthropic }, in: record, families: ModelFamilies(record), now: words.now)
    }

    /// In place of an answer, when there is no account to say it on.
    var none: String? { listed.isEmpty ? "No Claude account to show: none has been added, or every one is hidden in QotaFolio's Settings." : nil }

    /// "Mon 28 Dec 14:02 (Europe/London)".
    func moment(_ at: Date) -> String { "\(words.date(at)) (\(words.calendar.timeZone.identifier))" }

    func share(_ account: Account) -> ShareOfAccount { ShareOfAccount(prices: prices[account.id]) }
    func on(_ account: Account, _ estimate: Estimate) -> EstimateOnAccount { EstimateOnAccount(estimate, at: prices[account.id]) }

    /// A later moment beside an earlier one: the clock alone on the same day.
    func time(_ moment: Date, after earlier: Date) -> String {
        words.calendar.isDate(moment, inSameDayAs: earlier) ? words.clock(moment) : words.date(moment)
    }

    /// "Personal (Claude), this session's account, read 1 min ago".
    func heading(_ account: Account) -> String { UsageText.heading(account, last(account), words: words, isSessions: account == theirs) }

    func troubles(_ account: Account) -> [String] {
        let own = readings.first { $0.first?.account == account.id } ?? []
        return UsageText.troubles(AccountNow(account, readings: own, asked: askings.first { $0.account == account.id }, words: words))
    }

    /// The limits that work of these models counts in, as they were last read: the week, the session's, and the own week of each
    /// model. A week that nothing has read is there with nil.
    func limits(_ account: Account, of families: Set<FanOut.Family>) -> [(kind: Limit.Kind, read: Limit?)] {
        let read = AccountNow.order(last(account)?.reading.limits ?? []).filter { limit in
            limit.kind == .week || limit.kind == .session || families.contains { $0.isCounted(by: limit.kind) }
        }
        return (read.contains { $0.kind == .week } ? [] : [(.week, nil)]) + read.map { ($0.kind, $0) }
    }

    /// What a reader has to know when the session's account is not among the listed.
    var whose: String? {
        theirs == nil ? "Which account this session runs on is not known."
            : isHidden ? "This session runs on an account that is hidden in QotaFolio's Settings." : nil
    }

    private func last(_ account: Account) -> SentReading? { newest.first { $0.account == account.id } }
}
