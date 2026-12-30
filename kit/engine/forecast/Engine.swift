import Foundation

extension Forecast {
    /// The forecast for one account, from its readings in time order.
    ///
    /// The method is "two-speed": the last three hours' burn, with the points of banked resets
    /// added back, says when a limit runs out; when the meter is quiet, the whole week's pace
    /// decides; inside one whole-percent step it stays silent. The model's week takes its speed
    /// from the week, scaled by the week's own mix of work.
    ///
    /// A reading without the week, or without the week's reset, cannot be placed in a week and is
    /// no poll. The week and the model's week get verdicts; a limit of any other period gets none.
    /// The model's week is read from every reading that carries it, so a poll that did not read it
    /// takes its latest reading of the week, and a poll before its first reading of the week has
    /// no verdict for it.
    public init(readings: [Reading]) {
        self.init(readings, verdictsOfNewestAlone: false)
    }

    /// The same forecast, with the verdicts of every poll or of the newest alone. A verdict reads its
    /// whole week again, so every poll's cost grows with the square of the week's polls. An account's
    /// card says the newest poll's and is built on the main actor, so it asks for that one, and its
    /// other polls carry no verdict.
    init(_ readings: [Reading], verdictsOfNewestAlone: Bool) {
        let m = Meters(readings)
        let found = findFalls(m)
        let weekLedger = Ledger(m, found, .week)
        let model = m.modelKind.map { ($0, Ledger(m, found, .model)) }

        let polls = m.readings.indices.map { i in
            let judged = !verdictsOfNewestAlone || i == m.readings.count - 1
            var verdicts: [Limit.Kind: Verdict] = judged ? [.week: verdict(poll: i, .week, weekLedger, week: weekLedger, m)] : [:]
            var givenBack: [Limit.Kind: Double] = [.week: weekLedger.givenBack[i]]
            var used: [Limit.Kind: Percent] = [.week: m.readings[i].limit(.week)!.used]
            if let (kind, ledger) = model, let read = m.modelRead[i] {
                if judged { verdicts[kind] = verdict(poll: i, .model, ledger, week: weekLedger, m) }
                givenBack[kind] = ledger.givenBack[i]
                used[kind] = read
            }
            return Poll(reading: m.readings[i], resets: m.resets[i], used: used, verdicts: verdicts, givenBack: givenBack)
        }
        let falls = found.map { fall in
            var givenBack: [Limit.Kind: Double] = [.week: fall.givenBackToWeek]
            if let kind = m.modelKind { givenBack[kind] = fall.givenBackToModel }
            return Fall(kind: fall.kind, before: m.readings[fall.index - 1], after: m.readings[fall.index], givenBack: givenBack)
        }
        self.init(polls: polls, falls: falls)
    }
}
