import Foundation

/// What one point of an account's week has lately taken, a point being one percent of the week. There are two prices in
/// dollars, because a dollar of a model with a limit of its own, Fable, takes about twice what a dollar of another
/// takes: that model's, and every other Claude model's together. An account with no such limit has one price for every
/// model. And there are the points of the five-hour session that go with one point of the week.
///
/// The prices follow a change of plan, or of how the provider counts, by themselves, because they are of the latest work.
struct PointPrices {
    /// The family with a limit of its own, `fable`.
    let ownLimit: String?
    /// Dollars for one point: of the family with its own limit, and of every other model.
    let own: Double?, others: Double?
    /// The session's points for one point of the week.
    let session: Double?

    /// The price that a family's work has on this account.
    func price(of family: FanOut.Family) -> Double? { family.rawValue == ownLimit ? own : others }

    /// - `spend`: the account's own.
    /// - `start`: when the record of spend began. Readings before it have points and no dollars.
    init(readings: [Reading], spend: [Spend], since start: Date?) {
        let limited = Meters(readings).modelKind?.name?.lowercased()
        let meters = Meters(start.map { start in readings.filter { $0.at >= start } } ?? [])
        func dollars(_ piece: ClosedRange<Int>, of counts: (String) -> Bool) -> Double {
            let (from, to) = (meters.t[piece.lowerBound], meters.t[piece.upperBound])
            return spend.reduce(0) { $1.at > from && $1.at <= to && counts($1.family) ? $0 + $1.dollars : $0 }
        }
        func modelPoints(_ piece: ClosedRange<Int>) -> Double { meters.rise(of: .model, over: piece) * modelShareOfWeek }
        ownLimit = limited
        own = Meters.perPoint(meters.pieces(of: .model), amount: { dollars($0) { $0 == limited } }, points: modelPoints)
        others = Meters.perPoint(meters.pieces(of: .week), amount: { dollars($0) { $0 != limited } }) {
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
    /// The prices of each Claude account. `claude` holds the hidden ones too.
    ///
    /// A row of spend says the week its session ran on. The account is the one whose readings held that week's reset,
    /// and a reset that two of them held names neither. A row from after its own week's reset is left out: its session
    /// had not yet read its new week.
    static func of(_ claude: [Account], in record: WorkRecord, families: ModelFamilies) -> [AccountID: PointPrices] {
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
            return (account, PointPrices(readings: readings, spend: spend[account] ?? [], since: start))
        })
    }
}
