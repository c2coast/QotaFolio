extension SpentLimitBack {
    /// Every limit the newest of an account's readings, in time order, finds back: a limit it reads
    /// below 100 that the latest earlier reading carrying that limit read at 100 with a reset. The
    /// trace samples each limit on its own spacing, so the reading just before the newest may not
    /// carry the limit at all. A limit that was not spent is never back, and a limit the newest
    /// reading does not carry is found when a reading carries it again.
    ///
    /// At a reset, by its time having come or by another reset time, any fall from 100 is back. With the
    /// same reset only a fall of more than a point is, and it is a banked reset, which gives back many.
    /// A fall of a point or less is no sign of points given back: a limit can read 100 on the tenths of
    /// an answer alone, and 99 when the next answer's tenths say 99.9 or are left out, while it is still
    /// closed. The forecast ignores a fall that small too, in `findFalls`.
    public static func newest(in readings: some BidirectionalCollection<Reading>) -> [SpentLimitBack] {
        guard let newest = readings.last else { return [] }
        let earlier = readings.dropLast()
        return newest.limits.compactMap { now in
            guard now.used.value < 100,
                  let spent = earlier.last(where: { $0.limit(now.kind) != nil })?.limit(now.kind),
                  spent.used.value >= 100, let until = spent.resets else { return nil }
            let reset = newest.at >= until.instant || now.resets != until
            guard reset || spent.used.value - now.used.value > 1 else { return nil }
            return SpentLimitBack(account: newest.account, limit: now.kind, spentUntil: until, how: reset ? .reset : .banked)
        }
    }
}

extension SpentLimitBack {
    /// What the alert says, the account named by the app: "Personal's week is back. It reset
    /// Wed 21:00." A banked reset: "Personal's week is back early. A banked reset gave its points
    /// back before Wed 21:00."
    public func sentence(account name: String, words: TimeWords) -> String {
        let until = words.day(spentUntil.instant)
        switch how {
        case .reset: return "\(name)'s \(subject) is back. It reset \(until)."
        case .banked: return "\(name)'s \(subject) is back early. A banked reset gave its points back before \(until)."
        }
    }

    /// "week", "Fable week", "session", "limit of 30 days". A labelled limit is said by its label in
    /// the model's place: "Spark week".
    private var subject: String {
        let model = limit.name.map { "\($0) " } ?? ""
        switch limit.period {
        case .week: return model + "week"
        case .session: return model + "session"
        case .other(let seconds): return model + "limit of " + TimeWords.length(seconds)
        }
    }
}
