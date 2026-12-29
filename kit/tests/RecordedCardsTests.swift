import Foundation
import Kit
import Testing

/// The cards of the recordings that show each standing, built here from the numbers of each
/// `recording.json` and its answers. The lines expected are those of the recording's `says.txt`, worked
/// by hand in its comment: a card's label, then its spoken value, one sentence a line. Each is said on
/// Thu 26 Nov 2026 at 14:05 in London.
@Suite("The recordings' cards")
struct RecordedCardsTests {
    static let zone = TimeZone(identifier: "Europe/London")!

    static func november(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    static let session = Limit.Kind(model: nil, period: .session)

    /// A history as the stage seeds it: the week rising evenly from nothing at `start` to `used` at 14:00
    /// on Thu 26, read every half hour.
    static func rising(to used: Double, from start: Date, resets: Date, plan: String, _ id: AccountID) -> [SentReading] {
        let end = november(26, 14)
        return stride(from: start, through: end, by: 1800).map { at in
            SentReading(account: id, at: at, limits: [
                .init(kind: .week, used: used * at.timeIntervalSince(start) / end.timeIntervalSince(start), resets: resets),
            ], plan: plan)
        }
    }

    static func failed(_ id: AccountID, _ reason: NoReading) -> Asking {
        Asking(account: id, at: november(26, 14, 5), trigger: .scheduled, took: .seconds(1), outcome: .noReading(reason))
    }

    /// The card's lines: its label, and what it speaks.
    static func card(_ account: Account, _ readings: [SentReading], asked: Asking? = nil) -> [String] {
        let now = AccountNow(account, readings: readings, asked: asked, words: TimeWords(timeZone: zone, now: november(26, 14, 5)))
        return [now.label, now.spoken]
    }

    @Test("face, Spare: used up until its session resets, with a plan")
    func faceSpare() {
        let spare = Account.made("Spare", .openai)
        let answer = SentReading(account: spare.id, at: Self.november(26, 14, 5), limits: [
            .init(kind: Self.session, used: 100, resets: Date(timeIntervalSince1970: 1_795_704_720)),
            .init(kind: .week, used: 88, resets: Date(timeIntervalSince1970: 1_795_759_200)),
        ], plan: "Pro 20x", credits: .init(count: 796, dollars: 31.84))
        let history = Self.rising(to: 88, from: Self.november(20, 6), resets: Self.november(27, 6), plan: "Pro 20x", spare.id)
        #expect(Self.card(spare, history + [answer]) == ["Spare, ChatGPT", [
            "Pro 20x.",
            "Spent, back at Thu 14:52.",
            "Weekly, 88% used, resets Fri 06:00, lasts with about 3% left.",
            "Session, 100% used, resets Thu 14:52.",
        ].joined(separator: " ")])
    }

    @Test("states, Attilus: the provider was not reached, and the old numbers stay with their time")
    func statesAttilus() {
        let attilus = Account.made("Attilus", .anthropic)
        let history = [(Self.november(26, 8, 43), 55.0, 40.0), (Self.november(26, 13, 13), 62, 71)].map { at, week, session in
            SentReading(account: attilus.id, at: at, limits: [
                .init(kind: .week, used: week, resets: nil),
                .init(kind: Self.session, used: session, resets: Self.november(26, 15, 43)),
            ])
        }
        #expect(Self.card(attilus, history, asked: Self.failed(attilus.id, .unavailable)) == ["Attilus, Anthropic", [
            "Weekly, 62% used.",
            "Session, 71% used, resets Thu 15:43.",
            "No reading at Thu 14:05. The provider could not be reached.",
            "Numbers as of Thu 13:13.",
        ].joined(separator: " ")])
    }

    @Test("states, Work: never answered, so it waits")
    func statesWork() {
        #expect(Self.card(.made("Work", .openai), []) == ["Work, ChatGPT", "Waiting for the first reading."])
    }

    @Test("states, Spare: never read, and its sign-in was refused for good")
    func statesSpare() {
        let spare = Account.made("Spare", .openai, .needsSignIn(failedRevision: nil))
        #expect(Self.card(spare, [], asked: Self.failed(spare.id, .needsSignIn))
            == ["Spare, ChatGPT", "No reading at Thu 14:05. The account needs a new sign-in."])
    }

    @Test("mixed, Family ChatGPT: it needs a sign-in and nothing asked it, and the old numbers stay with their time")
    func mixedFamily() {
        let family = Account.made("Family ChatGPT", .openai, .needsSignIn(failedRevision: nil))
        let history = Self.rising(to: 74, from: Self.november(23, 8), resets: Self.november(30, 8), plan: "Plus", family.id)
        #expect(Self.card(family, history) == ["Family ChatGPT, ChatGPT", [
            "Plus.",
            "Weekly, 74% used, resets Mon 08:00, runs out around Fri 17:15.",
            "Needs sign-in.",
            "Numbers as of Thu 14:00.",
        ].joined(separator: " ")])
    }
}
