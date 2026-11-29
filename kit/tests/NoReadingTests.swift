import Foundation
import Kit
import Testing

/// What the app says of an account whose newest asking brought no reading, on made-up readings in
/// UTC, worked by hand. The account read Wed 3 Dec 2025 at 12:00: the week at 47 used, so 53 left,
/// resetting Fri 5 Dec 13:00. It was asked again at 12:05 and got no reading. The moment is 12:10.
/// At the week's pace, 47 points in 119 of its 168 hours land at 66.4, so the week lasts with about
/// 34 left.
@Suite("No reading, with its reason")
struct NoReadingTests {
    static let account = AccountID("N")
    static let read = date(3, 12, 0), failed = date(3, 12, 5), moment = date(3, 12, 10)

    static func date(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: 2025, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func reading(at: Date) -> Reading {
        Reading(account: account, at: at, limits: [Limit(kind: .week, used: Percent(47)!, resets: ResetTime(date(5, 13, 0)))])
    }

    static func asking(_ reason: NoReading, at: Date = failed) -> Asking {
        Asking(account: account, at: at, trigger: .scheduled, took: .seconds(1), outcome: .noReading(reason))
    }

    static func words(at: Date = moment, twelveHour: Bool = false) -> TimeWords {
        TimeWords(timeZone: TimeZone(identifier: "UTC")!, twelveHour: twelveHour, now: at)
    }

    /// Each reason and what follows "No reading at Wed 12:05. ", written by hand.
    static let reasons: [(NoReading, String)] = [
        (.rateLimited, "The provider asked the app to slow down"),
        (.unavailable, "The provider could not be reached"),
        (.unreadableAnswer, "The provider’s answer could not be read"),
        (.signInRefused, "The provider refused the sign-in"),
        (.needsSignIn, "The account needs a new sign-in"),
        (.signInUnreadable, "The sign-in in the Keychain could not be read"),
        (.keychainUnavailable, "The Keychain could not be reached"),
        (.misconfigured, "The account’s setup needs a repair in Settings"),
    ]

    @Test("Every reason has its sentence")
    func everyReason() {
        #expect(Set(Self.reasons.map(\.0)) == Set(NoReading.allCases))
    }

    @Test("With a reading before it, the last reading stays with its time, and the sentence says why", arguments: reasons)
    func afterAReading(reason: NoReading, why: String) throws {
        let now = try #require(AccountNow(readings: [Self.reading(at: Self.read)], asked: Self.asking(reason), words: Self.words()))
        #expect(now.failed == AccountNow.Failed(reason: reason, at: Self.failed, sentence: "No reading at Wed 12:05. \(why)."))
        #expect(now.readWords == "Wed 12:00")
        #expect(now.rows.map(\.spoken) == ["Weekly, 47% used, resets Fri 13:00, lasts with about 34% left."])
        #expect(now.menuBar == AccountNow.MenuBar(
            fill: .init(limit: .week, left: 53, level: .plenty),
            text: "53% left this week, as of Wed 12:00. No reading at Wed 12:05. \(why)",
            spoken: "53 percent left this week, as of Wed 12:00. No reading at Wed 12:05. \(why)"))
    }

    @Test("With no reading at all, the sentence is all there is", arguments: reasons)
    func withNoReading(reason: NoReading, why: String) throws {
        let now = try #require(AccountNow(readings: [], asked: Self.asking(reason), words: Self.words()))
        #expect(now.account == Self.account)
        #expect(now.failed?.sentence == "No reading at Wed 12:05. \(why).")
        #expect(now.read == nil && now.readWords == nil && now.rows.isEmpty && now.week == nil)
        #expect(now.menuBar == AccountNow.MenuBar(fill: nil, text: "no reading at Wed 12:05. \(why)", spoken: "no reading at Wed 12:05. \(why)"))
    }

    @Test("A reading after the failed asking clears it")
    func aLaterReadingClears() throws {
        let readings = [Self.reading(at: Self.read), Self.reading(at: Self.date(3, 12, 8))]
        let now = try #require(AccountNow(readings: readings, asked: Self.asking(.unavailable), words: Self.words()))
        #expect(now.failed == nil)
        #expect(now.readWords == "Wed 12:08")
        #expect(now.menuBar.text == "53% left this week")
    }

    @Test("A newest asking that came back with a reading says nothing of a failure")
    func aReadingAsking() throws {
        let sent = SentReading(account: Self.account, at: Self.read,
                               limits: [SentReading.Limit(kind: .week, used: 47, resets: Self.date(5, 13, 0), severity: nil)],
                               plan: nil, extraUsage: nil, credits: nil)
        let asked = Asking(account: Self.account, at: Self.read, trigger: .scheduled, took: .seconds(1), outcome: .reading(sent))
        let now = try #require(AccountNow(readings: [Self.reading(at: Self.read)], asked: asked, words: Self.words()))
        #expect(now.failed == nil)
        #expect(AccountNow(readings: [], asked: asked, words: Self.words()) == nil)
    }

    @Test("A failed asking after the moment is not said yet")
    func afterTheMoment() throws {
        let now = try #require(AccountNow(readings: [Self.reading(at: Self.read)], asked: Self.asking(.unavailable),
                                          words: Self.words(at: Self.date(3, 12, 3))))
        #expect(now.failed == nil)
        #expect(AccountNow(readings: [], asked: Self.asking(.unavailable), words: Self.words(at: Self.date(3, 12, 3))) == nil)
    }

    @Test("The time is said by the time words: on a 12-hour clock, and with its date a week on")
    func timeWords() throws {
        let twelve = try #require(AccountNow(readings: [], asked: Self.asking(.rateLimited), words: Self.words(twelveHour: true)))
        #expect(twelve.failed?.sentence == "No reading at Wed 12:05 PM. The provider asked the app to slow down.")
        let later = try #require(AccountNow(readings: [Self.reading(at: Self.read)], asked: Self.asking(.signInRefused),
                                            words: Self.words(at: Self.date(10, 9, 0))))
        #expect(later.failed?.sentence == "No reading at Wed 3 Dec 12:05. The provider refused the sign-in.")
        #expect(later.readWords == "Wed 3 Dec 12:00")
    }
}
