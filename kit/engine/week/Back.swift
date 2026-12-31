import Foundation

extension SpentLimitBack {
    /// Every limit the newest of an account's readings, in time order, finds back: a limit it reads
    /// below 100, whose last earlier reading at 100 has a reset, where no reading between the two found
    /// it back. The trace samples each limit on its own spacing, so a reading may not carry the limit at
    /// all. A limit that was not spent is never back, and a limit the newest reading does not carry is
    /// found when a reading carries it again.
    ///
    /// Once the reset's time has come, any fall from 100 is back, at its reset. Before it a dip of a
    /// point or less is not back: a limit can read 100 on the tenths of an answer alone, and 99 when the
    /// next answer's tenths say 99.9 or are left out, while it is still closed. A larger fall is back
    /// early, as a banked reset, whatever reset time the later reading names, except within half of the
    /// step to which a reset time is kept, `ResetTime.halfStep`, before the reset's time. A time still to
    /// come is not when the limit reset, and the two returns have their own keys, so a limit that is used
    /// up again is told at its reset too. The instant a provider sent can lie that far before the kept
    /// time, so the reset itself can have come, and there a reading that names another reset time or none
    /// has met it. On a real record, right after a reset the provider's answer names no reset time in 5 of
    /// 16 returns, and only a limit at 0 comes without one, so a reading without a reset time is an
    /// ordinary one.
    ///
    /// A limit that dipped so is still spent, so what brings it back later is found past the dip, and the
    /// fall is measured from the 100. The forecast ignores a fall of a point or less too, in `findFalls`,
    /// but measures each reading from the one just before it.
    ///
    /// The app hands it the week before the newest reading and one reading older than that, as
    /// `Recorder.recentReadings` bounds them. So after a dip and more than a week with no reading, the
    /// reading at 100 is gone, and the limit's return is not told.
    public static func newest(in readings: some BidirectionalCollection<Reading>) -> [SpentLimitBack] {
        guard let newest = readings.last else { return [] }
        let earlier = readings.dropLast()
        return newest.limits.compactMap { now in
            guard now.used.value < 100,
                  let spent = earlier.lastIndex(where: { ($0.limit(now.kind)?.used.value ?? 0) >= 100 }),
                  let until = earlier[spent].limit(now.kind)?.resets,
                  let how = how(now, at: newest.at, spentUntil: until) else { return nil }
            let isFirst = earlier[earlier.index(after: spent)...].allSatisfy { reading in
                reading.limit(now.kind).flatMap { Self.how($0, at: reading.at, spentUntil: until) } == nil
            }
            return isFirst ? SpentLimitBack(account: newest.account, limit: now.kind, spentUntil: until, how: how) : nil
        }
    }

    /// How a limit that read 100 until `until` is back in a later reading that reads it below 100, or nil
    /// where it is still spent.
    private static func how(_ limit: Limit, at: Date, spentUntil until: ResetTime) -> How? {
        if at >= until.instant { return .reset }
        if 100 - limit.used.value <= 1 { return nil }
        if limit.resets != until, at >= until.instant - ResetTime.halfStep { return .reset }
        return .banked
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
