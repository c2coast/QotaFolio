import Foundation
import Kit

/// One visible account of a recording at its moment, Thu 26 Nov 2026 at 14:05 in the recording's zone: its
/// history as `recording.json` gives it, a few points of each limit and the minutes between two polls, then
/// what the launch's asking brought, the limits and the credits of its answer or the reason there is none. Every number is
/// copied by hand from the recording, or worked out by hand where the entry says so, so that a card is worked out here
/// with none of the app's code.
struct RecordedCard {
    var account: Account
    var plan: String?
    var every = 30
    var history: [History] = []
    var answer: [SentReading.Limit] = []
    var credits: SentReading.Credits?
    var failed: NoReading?
    var zone = RecordedCard.london

    /// A limit's points, each a time and the percent used, and when it resets.
    struct History {
        let kind: Limit.Kind
        let points: [(at: Date, used: Double)]
        let resets: Date?

        init(_ kind: Limit.Kind, _ points: [(Date, Double)], resets: Date?) {
            (self.kind, self.points, self.resets) = (kind, points.map { (at: $0.0, used: $0.1) }, resets)
        }

        /// The percent used at `t`, on the straight line between two points. None outside them.
        func used(at t: Date) -> Double? {
            guard let next = points.firstIndex(where: { $0.at >= t }) else { return nil }
            guard points[next].at > t else { return points[next].used }
            guard next > 0 else { return nil }
            let (a, b) = (points[next - 1], points[next])
            return a.used + (b.used - a.used) * t.timeIntervalSince(a.at) / b.at.timeIntervalSince(a.at)
        }
    }

    var now: AccountNow {
        let moment = Self.at(26, 14, 5, zone)
        let polls = history.flatMap(\.points).map(\.at)
        var readings = polls.isEmpty ? [] : stride(from: polls.min()!, through: polls.max()!, by: Double(every * 60)).map { t in
            SentReading(account: account.id, at: t, limits: history.compactMap { limit in
                limit.used(at: t).map { .init(kind: limit.kind, used: $0, resets: limit.resets.flatMap { $0 > t ? $0 : nil }) }
            }, plan: plan)
        }
        if !answer.isEmpty || credits != nil {
            readings.append(SentReading(account: account.id, at: moment, limits: answer, plan: plan, credits: credits))
        }
        let asked = failed.map { Asking(account: account.id, at: moment, trigger: .scheduled, took: .seconds(1), outcome: .noReading($0)) }
        return AccountNow(account, readings: readings, asked: asked, words: TimeWords(timeZone: zone, now: moment))
    }

    // MARK: - The numbers

    static let london = TimeZone(identifier: "Europe/London")!
    static let newYork = TimeZone(identifier: "America/New_York")!
    static let session = Limit.Kind(model: nil, period: .session), fable = Limit.Kind.modelWeek("Fable")

    static let month = Limit.Kind(model: nil, period: .other(seconds: 2_592_000))

    /// A time in November 2026. The 31st day is the first of December.
    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ zone: TimeZone = london) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    static func limit(_ kind: Limit.Kind, _ used: Double, _ resets: Date) -> SentReading.Limit {
        .init(kind: kind, used: used, resets: resets)
    }

    /// The Personal of `face`, which `failing` and `states` hold too.
    static let personal = RecordedCard(
        account: .made("Personal", .anthropic),
        history: [
            History(.week, [(at(20, 13), 0), (at(26, 14), 47)], resets: at(27, 13)),
            History(fable, [(at(20, 13), 0), (at(26, 14), 8)], resets: at(27, 13)),
        ],
        answer: [limit(session, 38, at(26, 16, 45)), limit(.week, 47, at(27, 13)), limit(fable, 8, at(27, 13))])

    /// The accounts of each recording whose numbers are its own. `all` adds the recording made from these.
    static let own: [String: [RecordedCard]] = [
        "credits-only": [
            RecordedCard(account: .made("Studio", .openai), plan: "Business", credits: .init(count: 312, dollars: 12.48)),
        ],
        "face": [
            personal,
            RecordedCard(
                account: .made("Venture", .anthropic),
                history: [History(.week, [(at(22, 18), 0), (at(26, 11), 50), (at(26, 14), 62)], resets: at(29, 18))],
                answer: [limit(.week, 62, at(29, 18))]),
            RecordedCard(
                account: .made("Work", .openai), plan: "Plus",
                history: [History(.week, [(at(23, 8), 0), (at(26, 14), 37)], resets: at(30, 8))],
                answer: [limit(session, 18, at(26, 17)), limit(.week, 37, at(30, 8))]),
            RecordedCard(
                account: .made("Spare", .openai), plan: "Pro 20x",
                history: [History(.week, [(at(20, 6), 0), (at(26, 14), 88)], resets: at(27, 6))],
                answer: [limit(session, 100, at(26, 14, 52)), limit(.week, 88, at(27, 6))]),
        ],
        "failing": [
            personal,
            RecordedCard(
                account: .made("Venture", .anthropic),
                history: [
                    History(.week, [(at(22, 18, 27), 0), (at(26, 13, 27), 55)], resets: at(29, 18)),
                    History(session, [(at(26, 8, 57), 40), (at(26, 13, 27), 71)], resets: at(26, 15, 43)),
                ],
                failed: .rateLimited),
            RecordedCard(account: .made("Work", .openai), failed: .unavailable),
        ],
        "hidden": [
            RecordedCard(account: .made("Shown", .anthropic), answer: [limit(session, 20, at(26, 18))]),
        ],
        "mixed": [
            RecordedCard(
                account: .made("Personal Claude", .anthropic),
                history: [
                    History(.week, [(at(23, 10), 0), (at(26, 14), 30)], resets: at(30, 10)),
                    History(fable, [(at(23, 10), 0), (at(26, 14), 56)], resets: at(30, 10)),
                ],
                answer: [limit(session, 100, at(26, 16)), limit(.week, 30, at(30, 10)), limit(fable, 56, at(30, 10))]),
            RecordedCard(
                account: .made("Work ChatGPT", .openai), plan: "Plus",
                history: [
                    History(.week, [(at(23, 8), 0), (at(26, 14), 37)], resets: at(30, 8)),
                    History(session, [(at(26, 12), 10), (at(26, 14), 18)], resets: at(26, 17)),
                ],
                failed: .unreadableAnswer),
            RecordedCard(
                account: .made("Research Claude", .anthropic),
                history: [History(.week, [(at(24, 9), 0), (at(26, 14), 22)], resets: at(31, 9))],
                answer: [limit(session, 5, at(26, 18, 30)), limit(.week, 22, at(31, 9))]),
            // It has no sign-in, so the launch marks it and asks nothing.
            RecordedCard(
                account: .made("Family ChatGPT", .openai, .needsSignIn(failedRevision: nil)), plan: "Plus",
                history: [History(.week, [(at(23, 8), 0), (at(26, 14), 74)], resets: at(30, 8))]),
            RecordedCard(
                account: .made("Archive Claude", .anthropic),
                history: [History(.week, [(at(20, 13), 0), (at(26, 14), 53)], resets: at(27, 13))],
                answer: [
                    limit(session, 48, at(26, 19)), limit(.week, 53, at(27, 13)),
                    limit(Limit.Kind(label: "Lumen", period: .week), 45, at(27, 13)),
                ]),
        ],
        "new-account": [
            RecordedCard(
                account: .made("New account", .anthropic), every: 5,
                history: [
                    History(.week, [(at(26, 13, 50), 3), (at(26, 14), 4)], resets: at(32, 12)),
                    History(session, [(at(26, 13, 50), 5), (at(26, 14), 7)], resets: at(26, 18, 50)),
                ],
                answer: [limit(session, 8, at(26, 18, 50)), limit(.week, 5, at(32, 12))]),
        ],
        "other-length": [
            RecordedCard(account: .made("Client", .openai), plan: "Team", answer: [limit(month, 36, at(41, 10))]),
        ],
        "spent-back": [
            RecordedCard(
                account: .made("Spare", .openai), plan: "Pro 20x",
                history: [
                    History(.week, [(at(23, 8), 0), (at(26, 13, 30), 40)], resets: at(30, 8)),
                    History(session, [(at(26, 9), 60), (at(26, 11), 100), (at(26, 13, 30), 100)], resets: at(26, 14)),
                ],
                answer: [limit(session, 0, at(26, 19)), limit(.week, 40, at(30, 8))]),
        ],
        "spent-signed-out": [
            // The renewal of each is refused for good, which ends the sign-in.
            RecordedCard(
                account: .made("Personal", .anthropic, .needsSignIn(failedRevision: nil)),
                history: [
                    History(.week, [(at(23, 10), 0), (at(25, 20, 30), 22), (at(25, 21, 30), 22)], resets: at(30, 10)),
                    History(session, [(at(25, 18), 0), (at(25, 20, 30), 100), (at(25, 21, 30), 100)], resets: at(25, 23)),
                ],
                failed: .needsSignIn),
            RecordedCard(
                account: .made("Spare", .openai, .needsSignIn(failedRevision: nil)), plan: "Plus",
                history: [History(.week, [(at(20, 9), 0), (at(25, 19), 100), (at(25, 21), 100)], resets: at(27, 9))],
                failed: .needsSignIn),
        ],
        "states": [
            personal,
            RecordedCard(
                account: .made("Venture", .anthropic),
                history: [
                    History(.week, [(at(26, 8, 43), 55), (at(26, 13, 13), 62)], resets: nil),
                    History(session, [(at(26, 8, 43), 40), (at(26, 13, 13), 71)], resets: at(26, 15, 43)),
                ],
                failed: .unavailable),
            // Its request is never answered.
            RecordedCard(account: .made("Work", .openai)),
            // Its renewal is refused for good, which ends the sign-in.
            RecordedCard(account: .made("Spare", .openai, .needsSignIn(failedRevision: nil)), failed: .needsSignIn),
        ],
        "two-accounts": [
            RecordedCard(
                account: .made("work", .anthropic),
                history: [
                    History(.week, [(at(20, 13, 0, newYork), 0), (at(26, 14, 0, newYork), 58)], resets: at(27, 13, 0, newYork)),
                    History(fable, [(at(20, 13, 0, newYork), 0), (at(26, 14, 0, newYork), 31)], resets: at(27, 13, 0, newYork)),
                ],
                answer: [
                    limit(session, 12, at(26, 16, 0, newYork)), limit(.week, 58, at(27, 13, 0, newYork)), limit(fable, 31, at(27, 13, 0, newYork)),
                ],
                zone: newYork),
            RecordedCard(
                account: .made("home", .anthropic),
                history: [
                    History(.week, [(at(21, 9, 0, newYork), 0), (at(26, 11, 0, newYork), 60), (at(26, 14, 0, newYork), 72)], resets: at(28, 9, 0, newYork)),
                ],
                answer: [limit(session, 40, at(26, 17, 0, newYork)), limit(.week, 72, at(28, 9, 0, newYork))],
                zone: newYork),
        ],
        "week-used-up-in-tenths": [
            // The answer's week is 99 whole and 100.0 in tenths, so it is used up: 100 here, worked by hand.
            RecordedCard(
                account: .made("Personal", .anthropic),
                history: [
                    History(.week, [(at(20, 13), 0), (at(26, 14), 98)], resets: at(27, 13)),
                    History(fable, [(at(20, 13), 0), (at(26, 14), 80)], resets: at(27, 13)),
                ],
                answer: [limit(session, 22, at(26, 16, 45)), limit(.week, 100, at(27, 13)), limit(fable, 81, at(27, 13))]),
        ],
    ]
}
