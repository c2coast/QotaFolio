import Foundation

/// What one point of an account's week takes, a point being one percent of the week. There are three prices in dollars,
/// because a dollar of one model does not take what a dollar of another does: that of the model with a limit of its own,
/// Fable, that of Opus and that of Sonnet. Haiku counts with Opus, because its work is too small to weigh, and so does
/// Fable on an account with no limit of Fable's own. And there are the points of the five-hour session that go with one
/// point of the week.
///
/// An account whose record cannot tell Opus's price from Sonnet's has one of them assumed from the other.
/// The prices follow a change of plan, or of how the provider counts, by themselves, as `PriceWindow` says.
struct PointPrices {
    /// The family with a limit of its own, `fable`.
    let ownLimit: String?
    /// The work that the prices stand on: of the family with its own limit, and of every other model.
    let own: PriceWindow, others: PriceWindow
    /// The session's points for one point of the week.
    let session: Double?

    /// Where a family's price comes from: the window, and the column of it that the family's work counts in.
    func place(of family: FanOut.Family) -> (window: PriceWindow, column: PriceWindow.Column) {
        family.rawValue == ownLimit ? (own, .main) : (others, family == .sonnet ? .sonnet : .main)
    }

    /// The price that a family's work has on this account.
    func price(of family: FanOut.Family) -> Double? {
        let (window, column) = place(of: family)
        return window.price?.dollars(column)
    }

    /// - `spend`: the account's own, oldest first.
    /// - `start`: when the record of spend began. Readings before it have points and no dollars.
    init(readings: [Reading], spend: [Spend], since start: Date?) {
        let limited = Meters(readings).modelKind?.name?.lowercased()
        let meters = Meters(start.map { start in readings.filter { $0.at >= start } } ?? [])
        func modelPoints(_ piece: ClosedRange<Int>) -> Double { meters.rise(of: .model, over: piece) * modelShareOfWeek }
        /// The pieces of a meter, each with its points and the dollars of the families that count there.
        func window(over meter: Meters.Meter, points: (ClosedRange<Int>) -> Double) -> PriceWindow {
            var rows = spend[...]
            return PriceWindow(meters.pieces(of: meter).map { piece in
                let (from, to) = (meters.t[piece.lowerBound], meters.t[piece.upperBound])
                var part = PriceWindow.Stretch(start: from, points: points(piece))
                rows = rows.drop { $0.at <= from }
                for row in rows.prefix(while: { $0.at <= to }) where (row.family == limited) == (meter == .model) {
                    if meter == .week, row.family == FanOut.Family.sonnet.rawValue {
                        part.sonnet += row.dollars
                    } else {
                        part.main += row.dollars
                    }
                }
                return part
            })
        }
        ownLimit = limited
        own = window(over: .model, points: modelPoints)
        others = window(over: .week) { meters.rise(of: .week, over: $0) - modelPoints($0) }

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
