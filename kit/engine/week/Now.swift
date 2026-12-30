import Foundation

extension AccountNow {
    /// The account at the moment the words are said, `words.now`, from its readings in time order and
    /// its newest asking. It never fails: an account that was never read still has a standing.
    ///
    /// Whether the account needs a sign-in is its own status, and nothing else. The rest of the
    /// standing is what came last at or before the moment, the newest reading or a failed asking.
    public init(_ account: Account, readings: [SentReading], asked: Asking?, words: TimeWords) {
        let known = readings[..<Self.end(of: readings, at: words.now)]
        let newest = known.last, limited = newest.flatMap { $0.limits.isEmpty ? nil : $0.reading }
        let failed = Failed(asked, of: account, after: newest?.at, in: words)
        let standing: Standing = if case .needsSignIn = account.status {
            .needsSignIn(failed)
        } else if let failed {
            .failed(failed)
        } else if newest == nil {
            .waiting
        } else {
            limited == nil ? .noLimit : .read
        }

        self.account = account
        self.standing = standing
        reading = limited.map { Read($0, among: known.map(\.reading), in: words) }
        plan = newest?.plan.flatMap { $0.isEmpty ? nil : $0 }
        spend = newest?.moneySentence(in: words.locale)
        menuBar = MenuBar(standing, newest: limited, in: words)
        self.words = words
    }

    /// The index after the last reading at or before the moment.
    private static func end(of readings: [SentReading], at moment: Date) -> Int {
        var end = readings.startIndex, high = readings.endIndex
        while end < high {
            let mid = (end + high) / 2
            if readings[mid].at <= moment { end = mid + 1 } else { high = mid }
        }
        return end
    }

    /// The readings of the week in force at the last of them, with the reading of the week before
    /// that last carries the week. Every verdict and picture of that week is the same as on the
    /// whole history, because the Engine reads no further back. It is found from the end, so its
    /// cost is the week's.
    static func lastWeek(of readings: ArraySlice<Reading>) -> ArraySlice<Reading> {
        guard let p = readings.lastIndex(where: { $0.limit(.week)?.resets != nil }) else { return readings }
        let start = min(readings[p].limit(.week)!.resets!.instant - secondsPerWeek, readings[p].at)
        guard let outside = readings[..<p].lastIndex(where: { $0.at < start }) else { return readings }
        return readings[(readings[...outside].lastIndex { $0.limit(.week)?.resets != nil } ?? outside + 1)...]
    }

    /// The week first, then each model's week, then the rest as the reading has them.
    static func order(_ limits: [Limit]) -> [Limit] {
        func rank(_ limit: Limit) -> Int { limit.kind == .week ? 0 : limit.kind.isModelWeek ? 1 : 2 }
        return limits.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }
}

extension AccountNow.Failed {
    /// The asking, when it ended in no reading, at or before the moment and after the newest reading. A
    /// reading that came after it, from any asking, clears it.
    ///
    /// An asking that ended because the account needed a new sign-in is not said once the account is
    /// signed in: it belongs to the sign-in before this one. A refused sign-in is said all the same,
    /// because the provider can refuse one that the account still holds, and the app asks on with it.
    init?(_ asked: Asking?, of account: Account, after newest: Date?, in words: TimeWords) {
        guard let asked, case .noReading(let reason) = asked.outcome, asked.at <= words.now, asked.at > newest ?? .distantPast,
              !(reason == .needsSignIn && account.status == .connected) else { return nil }
        self.init(reason: reason, at: asked.at, sentence: "No reading at \(words.day(asked.at)). \(reason.why).")
    }
}

extension AccountNow.Read {
    /// The newest reading, which holds a limit, at the moment the words are said. `known` is every
    /// reading up to it, in time order, and it is their last.
    ///
    /// The Engine reads the week of the poll in force and the poll before it, and nothing older,
    /// so its cost is one week's whatever the history holds. A forecast for a week whose reset has
    /// passed is not said: the rows say the reset, and the week has no picture. Nor is a run-out
    /// time that has passed with no newer reading: the polls have stopped, and the card's "As of"
    /// says how old the numbers are.
    init(_ newest: Reading, among known: [Reading], in words: TimeWords) {
        let now = words.now
        let forecast = Forecast(Array(AccountNow.lastWeek(of: known[...])), verdictsOfNewestAlone: true)
        let poll = forecast.poll(at: now)
        let reset = poll.map { now >= $0.resets.instant } ?? false
        let verdicts = (poll.flatMap { !reset && $0.reading.at == newest.at ? $0.verdicts : nil } ?? [:]).filter { _, verdict in
            if case .runsOut(let at, _, _) = verdict { return at > now }
            return true
        }
        let said = Said(words: words, weekSpent: (newest.limit(.week)?.used.value ?? 0) >= 100, week: verdicts[.week])

        at = newest.at
        self.words = words.day(newest.at)
        rows = AccountNow.order(newest.limits).map { said.row($0, verdicts[$0.kind], now: now) }
        week = forecast.picture(at: now).map { picture in
            reset ? AccountNow.Week(picture: nil, sentences: Sentences(forecast: said.weekReset(picture.resets), record: nil))
                : AccountNow.Week(picture: picture, sentences: picture.sentences(in: words))
        } ?? AccountNow.Week(picture: nil, sentences: Sentences(forecast: Said.noWeek(read: known.contains { $0.limit(.week) != nil }), record: nil))
        usedUp = AccountNow.UsedUp(newest.limits, at: now)
    }
}

extension AccountNow.UsedUp {
    /// Used up while any limit over every model is spent, whatever its length, and back when the last of
    /// them resets: at no named time when one of them names none. A limit whose reset has passed is not
    /// counted: nothing has been read of it since, and its row says it has reset.
    init?(_ limits: [Limit], at now: Date) {
        func reset(_ limit: Limit) -> Date { limit.resets?.instant ?? .distantFuture }
        let spent = AccountNow.order(limits).filter { $0.kind.scope == .everyModel && $0.used.value >= 100 && now < reset($0) }
        guard let last = spent.max(by: { reset($0) < reset($1) }) else { return nil }
        (limit, back) = (last.kind, last.resets)
    }
}

/// The words of the rows, and of a week with no picture.
private struct Said {
    let words: TimeWords
    let weekSpent: Bool
    /// The week's verdict at the poll, which a model's week's row reads.
    let week: Verdict?

    func row(_ limit: Limit, _ verdict: Verdict?, now: Date) -> AccountNow.Row {
        let name = limit.kind.title
        if let resets = limit.resets, now >= resets.instant {
            let reset = "reset \(words.day(resets.instant))"
            return AccountNow.Row(limit: limit.kind, title: name, state: .reset(at: resets, words: reset), spoken: "\(name), \(reset), not read since.")
        }
        let read = AccountNow.Row.Read(used: limit.used, level: Level(used: limit.used.value), percent: "\(Whole.percent(limit.used.value))%",
                                       resets: limit.resets.map { "resets \(words.day($0.instant))" },
                                       verdict: verdict.flatMap { self.verdict($0, limit) }, runsOut: verdict.flatMap { runsOut($0, limit) })
        let spoken = [name, "\(read.percent) used", read.resets, read.verdict].compactMap(\.self).joined(separator: ", ") + "."
        return AccountNow.Row(limit: limit.kind, title: name, state: .read(read), spoken: spoken)
    }

    /// The verdict in a few words when the Engine speaks. A silent verdict says nothing on the row,
    /// and the tapped card's sentence says why in its own words.
    func verdict(_ verdict: Verdict, _ limit: Limit) -> String? {
        if limit.kind.isModelWeek, weekFirst(before: verdict) { return "the week runs out first" }
        return switch verdict {
        case .spent: limit.kind != .week && weekSpent && limit.used.value < 100 ? "waits on the week" : "spent"
        case .silent: nil
        case .runsOut(let at, _, _): "runs out around \(words.quarterDay(at))"
        case .lasts(let landing, _, _): "lasts with about \(Whole.left(landing))% left"
        }
    }

    /// The row's run-out time without its "around", which a card of one line has no room for. The rows and the
    /// sentence of the same card, one press away, say that the time is about right.
    func runsOut(_ verdict: Verdict, _ limit: Limit) -> String? {
        guard case .runsOut(let at, _, _) = verdict, !(limit.kind.isModelWeek && weekFirst(before: verdict)) else { return nil }
        return "runs out \(words.quarterDay(at))"
    }

    /// Whether the week's verdict has the week run out before a model's week's own verdict ends:
    /// it runs out, and the model's week lasts or runs out no earlier. There the model's week's
    /// own time was right about half the time on the frozen record, and wrong by days, because
    /// its outcome falls past a spent week and a banked reset that no pace sees. Elsewhere it is
    /// as good as the week's. So its row says the week comes first, with no time.
    func weekFirst(before verdict: Verdict) -> Bool {
        guard case .runsOut(let week, _, _)? = self.week else { return false }
        switch verdict {
        case .lasts: return true
        case .runsOut(let at, _, _): return week <= at
        case .spent, .silent: return false
        }
    }

    func weekReset(_ reset: ResetTime) -> String {
        "The week reset \(words.day(reset.instant)), and has not been read since."
    }

    /// Why there is no week to draw: no reading carries it, or none carries its reset.
    static func noWeek(read: Bool) -> String {
        read ? "The provider gave no reset for the week, so there is no week to draw."
            : "This account has no weekly limit, so there is no week to draw."
    }
}

extension Limit.Kind {
    /// The account's session, over every model.
    static let session = Limit.Kind(model: nil, period: .session)

    /// "Weekly", "Fable", "Session", "Fable session", "30 days". The week is "Weekly", as the graph
    /// names it. A labelled kind is titled as a model's is, by its label: "Spark", "Spark session".
    var title: String {
        switch (name, period) {
        case (nil, .week): "Weekly"
        case (let model?, .week): model
        case (nil, .session): "Session"
        case (let model?, .session): "\(model) session"
        case (let model, .other(let seconds)): (model.map { "\($0), " } ?? "") + TimeWords.length(seconds)
        }
    }
}

extension NoReading {
    /// Why an asking brought no reading, as the sentence says it after "No reading at Thu 14:05. ".
    /// Each names who refused or what did not read, in words a person can act on.
    var why: String {
        switch self {
        case .rateLimited: "The provider asked the app to slow down"
        case .unavailable: "The provider could not be reached"
        case .unreadableAnswer: "The provider’s answer could not be read"
        case .signInRefused: "The provider refused the sign-in"
        case .needsSignIn: "The account needs a new sign-in"
        case .signInUnreadable: "The sign-in in the Keychain could not be read"
        case .keychainUnavailable: "The Keychain could not be reached"
        case .misconfigured: "The account’s setup needs a repair in Settings"
        }
    }
}
