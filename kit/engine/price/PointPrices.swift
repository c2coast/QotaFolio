import Foundation

/// What one point of an account's week has lately taken, a point being one percent of the week. There are three prices in
/// dollars, because a dollar of one model does not take what a dollar of another does: that of the model with a limit of
/// its own, Fable, that of Opus, and that of Sonnet, which is Opus's over `sonnetOverOpus`. Haiku counts with Opus, and
/// so does Fable on an account with no limit of Fable's own. And there are the points of the five-hour session that go
/// with one point of the week.
///
/// `sonnetOverOpus` was measured on two accounts of one person's record. A dollar of Sonnet counted 1.35 of Opus (1.29 to
/// 1.44) on the 5.5 models and 1.47 (1.33 to 1.57) on the 5.6 models, and a figure met outside, 1.37, agrees. It is a
/// constant and not learned account by account, because on that record learning it said the next stretch of work no
/// better, and a mix of models with paid credits in it bends what is learned.
///
/// A price stands on the pieces in which some of its work was done where the meter rose, between their last two polls. It
/// leaves out a piece whose dollars of that work come to zero, there or over all of it, with its points and dollars. The meter also
/// counts use that leaves no work on this Mac, chat above all, and a rise with none of the work beside it is not known to
/// be the work's. Work earlier in the piece is no sign that it is: a session's last cents can move no meter, and a chat
/// hours later ends their piece. For Fable's price that work is Fable's, and for the other every other model's. Where chat
/// and work share a rise, `Stretch` looks for the price that the chat did not bend. The session's points for a point of the week
/// need no work, so they are over every piece. A piece in which credits paid for work is left out of a price with its points
/// and dollars, because nothing says which of the dollars the meter did not count.
///
/// The prices follow a change of plan, or of how the provider counts, by the work after it. One that the provider has said
/// beforehand is in `CountedShare`, and is followed at once.
struct PointPrices {
    /// The family with a limit of its own, `fable`.
    let ownLimit: String?
    /// Dollars for one point: of the family with its own limit, and of Opus, from the work of every other model.
    let own: Double?, opus: Double?
    /// The session's points for one point of the week.
    let session: Double?

    /// How many dollars of Opus take what a dollar of Sonnet takes.
    static let sonnetOverOpus = 1.4

    /// The price that a family's work has on this account.
    func price(of family: FanOut.Family) -> Double? {
        if family.rawValue == ownLimit { return own }
        return family == .sonnet ? opus.map { $0 / Self.sonnetOverOpus } : opus
    }

    /// - `spend`: the account's own.
    /// - `start`: when the record of spend began. Readings before it have points and no dollars.
    /// - `now`: the moment the prices are asked for.
    init(readings: [Reading], spend: [Spend], since start: Date?, now: Date) {
        let limited = Meters(readings).modelKind?.name?.lowercased()
        let meters = Meters(start.map { start in readings.filter { $0.at >= start } } ?? [])
        let paid = meters.paidByCredits
        func price(
            of counts: (String) -> Bool, sonnet: Double = 1, on meter: Meters.Meter, points: (ClosedRange<Int>) -> Double
        ) -> Double? {
            let work = spend.filter { counts($0.family) }, used = meters.used(meter)
            let ordinary = Stretch.price(meters.pieces(of: meter)) { piece in
                guard !paid[piece].dropFirst().contains(true) else { return nil }
                // Dollars as an ordinary day counts them. They are turned and not the points, so a point is as many steps of the
                // meter as on any day.
                func dollars(after poll: Int) -> Double {
                    let (from, to) = (meters.t[poll], meters.t[piece.upperBound])
                    return work.reduce(0) {
                        guard $1.at > from, $1.at <= to else { return $0 }
                        return $0 + $1.dollars * CountedShare.at($1.at) * ($1.family == FanOut.Family.sonnet.rawValue ? sonnet : 1)
                    }
                }
                // Spend that a later minute takes back leaves a trace of a Double and not zero, as `RoomSpent` says of a post.
                let (whole, rise) = (dollars(after: piece.lowerBound), dollars(after: piece.upperBound - 1))
                guard abs(whole) >= 1e-9, abs(rise) >= 1e-9 else { return nil }
                let isWhole = [piece.lowerBound, piece.upperBound].allSatisfy { used[$0] == used[$0].rounded() }
                return Stretch(amount: whole, points: points(piece), isWhole: isWhole)
            }
            return ordinary.map { $0 / CountedShare.at(now.timeIntervalSince1970) }
        }
        func modelPoints(_ piece: ClosedRange<Int>) -> Double { meters.rise(of: .model, over: piece) * modelShareOfWeek }
        ownLimit = limited
        own = price(of: { $0 == limited }, on: .model, points: modelPoints)
        opus = price(of: { $0 != limited }, sonnet: Self.sonnetOverOpus, on: .week) {
            meters.rise(of: .week, over: $0) - modelPoints($0)
        }

        // The session needs no spend, so its readings may reach back before the record began.
        let weeks = Meters(readings.filter { $0.limit(.session) != nil })
        session = Meters.perPoint(weeks.pieces(of: .week), amount: { piece in
            zip(piece, piece.dropFirst()).reduce(0) { sum, pair in
                let (a, b) = (weeks.readings[pair.0].limit(.session)!, weeks.readings[pair.1].limit(.session)!)
                // Across its own reset, the rise is what the new session reads.
                return sum + (a.resets == b.resets ? max(0, b.used.value - a.used.value) : b.used.value)
            }
        }, points: { weeks.rise(of: .week, over: $0) })
    }

    /// One row of the record's spend, at the middle of its minute, which says the pair of polls it belongs to.
    struct Spend {
        let at: Double
        let family: String
        let dollars: Double
    }
}

extension PointPrices {
    /// The prices of each Claude account at a moment. `claude` holds the hidden ones too, because one can share a week's reset.
    ///
    /// A row of spend says the week its session ran on. The account is the one whose readings held that week's reset,
    /// and a reset that two of them held names neither. A row from after its own week's reset is left out: its session
    /// had not yet read its new week.
    static func of(_ claude: [Account], in record: WorkRecord, families: ModelFamilies, now: Date) -> [AccountID: PointPrices] {
        let ids = Set(claude.map(\.id))
        let histories = record.readings.filter { $0.first.map { ids.contains($0.account) } ?? false }
        var holders: [ResetTime: Set<AccountID>] = [:]
        for reading in histories.joined() {
            if let week = reading.limit(.week)?.resets { holders[week, default: []].insert(reading.account) }
        }
        var spend: [AccountID: [Spend]] = [:]
        var start: Date?
        for row in record.spend {
            guard let family = families[row.model] else { continue }
            let middle = row.at.addingTimeInterval(30)
            start = start ?? middle
            guard row.at < row.week.instant, let held = holders[row.week], held.count == 1 else { continue }
            spend[held.first!, default: []].append(Spend(at: middle.timeIntervalSince1970, family: family, dollars: row.dollars))
        }
        return Dictionary(uniqueKeysWithValues: histories.map { readings in
            let account = readings[0].account
            return (account, PointPrices(readings: readings, spend: spend[account] ?? [], since: start, now: now))
        })
    }
}
