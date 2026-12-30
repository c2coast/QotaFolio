import Foundation
import Kit
import Testing

/// Where an account stands and all that follows from it, a case for each row of each table: the
/// standing, its sentences, its step, the header's note, what VoiceOver says and the batteries' part.
/// Every account is the made-up one of `HandAccount`, and every word is written out by hand.
@Suite("Where an account stands")
struct AccountStandingTests {
    static let week = "Weekly, 47% used, resets Fri 13:00, lasts with about 34% left."
    static let refused = "No reading at Wed 12:05. The provider asked the app to slow down."

    /// An account at 12:10 and what is said of it. A menu bar with no fill reads and sounds the same.
    struct Case: CustomTestStringConvertible {
        let testDescription: String
        let now: AccountNow
        let standing: AccountNow.Standing
        var sentences: [String] = []
        var step: AccountNow.Step?
        var note: String?
        let spoken: String
        var fill: Int?
        let menuBar: String
        var menuBarSpoken: String?
    }

    static func failed(_ reason: NoReading, _ sentence: String) -> AccountNow.Failed {
        AccountNow.Failed(reason: reason, at: HandAccount.asked, sentence: sentence)
    }

    static let cases = [
        Case(testDescription: "read", now: HandAccount.now(), standing: .read, spoken: week,
             fill: 53, menuBar: "53% left this week", menuBarSpoken: "53 percent left this week"),
        Case(testDescription: "waiting", now: HandAccount.now(HandAccount.signedIn, []), standing: .waiting,
             sentences: ["Waiting for the first reading."], spoken: "Waiting for the first reading.",
             menuBar: "waiting for its first reading"),
        Case(testDescription: "no limit", now: HandAccount.now(HandAccount.signedIn, [HandAccount.reading([], plan: "Business")]), standing: .noLimit,
             sentences: ["The newest reading holds no limit."], spoken: "Business. The newest reading holds no limit.",
             menuBar: "its newest reading holds no limit"),
        Case(testDescription: "failed, with a reading", now: HandAccount.now(asked: HandAccount.failed(.rateLimited)),
             standing: .failed(failed(.rateLimited, refused)), sentences: [refused], note: "As of Wed 12:00",
             spoken: "\(week) \(refused) Numbers as of Wed 12:00.",
             fill: 53, menuBar: "53% left this week, as of Wed 12:00. No reading at Wed 12:05. The provider asked the app to slow down",
             menuBarSpoken: "53 percent left this week, as of Wed 12:00. No reading at Wed 12:05. The provider asked the app to slow down"),
        Case(testDescription: "failed, never read", now: HandAccount.now(HandAccount.signedIn, [], asked: HandAccount.failed(.rateLimited)),
             standing: .failed(failed(.rateLimited, refused)), sentences: [refused], step: .askAgain, spoken: refused,
             menuBar: "no reading at Wed 12:05. The provider asked the app to slow down"),
        Case(testDescription: "failed, after a reading with no limit",
             now: HandAccount.now(HandAccount.signedIn, [HandAccount.reading([])], asked: HandAccount.failed(.rateLimited)),
             standing: .failed(failed(.rateLimited, refused)), sentences: [refused], step: .askAgain, spoken: refused,
             menuBar: "no reading at Wed 12:05. The provider asked the app to slow down"),
        Case(testDescription: "failed on its setup, with a reading", now: HandAccount.now(asked: HandAccount.failed(.misconfigured)),
             standing: .failed(failed(.misconfigured, "No reading at Wed 12:05. The account’s setup needs a repair in Settings.")),
             sentences: ["No reading at Wed 12:05. The account’s setup needs a repair in Settings."], step: .openSettings, note: "As of Wed 12:00",
             spoken: "\(week) No reading at Wed 12:05. The account’s setup needs a repair in Settings. Numbers as of Wed 12:00.",
             fill: 53, menuBar: "53% left this week, as of Wed 12:00. No reading at Wed 12:05. The account’s setup needs a repair in Settings",
             menuBarSpoken: "53 percent left this week, as of Wed 12:00. No reading at Wed 12:05. The account’s setup needs a repair in Settings"),
        Case(testDescription: "failed on its setup, never read", now: HandAccount.now(HandAccount.signedIn, [], asked: HandAccount.failed(.misconfigured)),
             standing: .failed(failed(.misconfigured, "No reading at Wed 12:05. The account’s setup needs a repair in Settings.")),
             sentences: ["No reading at Wed 12:05. The account’s setup needs a repair in Settings."], step: .openSettings,
             spoken: "No reading at Wed 12:05. The account’s setup needs a repair in Settings.",
             menuBar: "no reading at Wed 12:05. The account’s setup needs a repair in Settings"),
        Case(testDescription: "needs a sign-in, with a reading", now: HandAccount.now(HandAccount.signedOut), standing: .needsSignIn(nil),
             sentences: ["Needs sign-in."], step: .signIn, note: "As of Wed 12:00", spoken: "\(week) Needs sign-in. Numbers as of Wed 12:00.",
             menuBar: "needs sign-in"),
        Case(testDescription: "needs a sign-in, never read", now: HandAccount.now(HandAccount.signedOut, []), standing: .needsSignIn(nil),
             sentences: ["Needs sign-in."], step: .signIn, spoken: "Needs sign-in.", menuBar: "needs sign-in"),
        Case(testDescription: "needs a sign-in, by its newest asking", now: HandAccount.now(HandAccount.signedOut, [], asked: HandAccount.failed(.needsSignIn)),
             standing: .needsSignIn(failed(.needsSignIn, "No reading at Wed 12:05. The account needs a new sign-in.")),
             sentences: ["No reading at Wed 12:05. The account needs a new sign-in."], step: .signIn,
             spoken: "No reading at Wed 12:05. The account needs a new sign-in.", menuBar: "needs sign-in"),
        Case(testDescription: "needs a sign-in, which the provider refused", now: HandAccount.now(HandAccount.signedOut, [], asked: HandAccount.failed(.signInRefused)),
             standing: .needsSignIn(failed(.signInRefused, "No reading at Wed 12:05. The provider refused the sign-in.")),
             sentences: ["No reading at Wed 12:05. The provider refused the sign-in."], step: .signIn,
             spoken: "No reading at Wed 12:05. The provider refused the sign-in.", menuBar: "needs sign-in"),
        Case(testDescription: "needs a sign-in, and the newest asking failed for its setup",
             now: HandAccount.now(HandAccount.signedOut, [], asked: HandAccount.failed(.misconfigured)),
             standing: .needsSignIn(failed(.misconfigured, "No reading at Wed 12:05. The account’s setup needs a repair in Settings.")),
             sentences: ["No reading at Wed 12:05. The account’s setup needs a repair in Settings.", "Needs sign-in."], step: .signIn,
             spoken: "No reading at Wed 12:05. The account’s setup needs a repair in Settings. Needs sign-in.", menuBar: "needs sign-in"),
    ]

    @Test("The standing, its sentences, its step, the header's note, VoiceOver's words and the battery", arguments: cases)
    func everyRow(_ row: Case) {
        #expect(row.now.standing == row.standing)
        #expect(row.now.sentences == row.sentences)
        #expect(row.now.step == row.step)
        #expect(row.now.note == row.note.map(AccountNow.Note.readAt))
        #expect(row.now.spoken == row.spoken)
        #expect(row.now.label == "Work, ChatGPT")
        #expect(row.now.menuBar.fill?.left == row.fill)
        #expect(row.now.menuBar.text == row.menuBar)
        #expect(row.now.menuBar.spoken == row.menuBarSpoken ?? row.menuBar)
    }

    // MARK: - Used up

    /// The limits of a reading at 12:00, and at 12:10 the note, the first words after the plan and the
    /// battery's words. The week resets Fri 5 Dec 13:00 and the session Wed 14:00, unless a row says
    /// otherwise. The 30 days reset on Mon 15 Dec, twelve days on, so their day has its date.
    @Test("A used-up account's header, VoiceOver and battery say it is back when the last of its spent limits resets", arguments: [
        ([HandAccount.session(100), HandAccount.week(47)], "Back at Wed 14:00", "Plus. Spent, back at Wed 14:00. Weekly, ",
         "53% left this week, 0% this session"),
        ([HandAccount.session(20), HandAccount.week(100)], "Back at Fri 13:00", "Plus. Spent, back at Fri 13:00. Weekly, ", "week spent, back Fri 13:00"),
        ([HandAccount.session(100), HandAccount.week(100)], "Back at Fri 13:00", "Plus. Spent, back at Fri 13:00. Weekly, ", "week spent, back Fri 13:00"),
        ([HandAccount.session(100), HandAccount.week(100, resets: HandAccount.date(3, 13, 0))], "Back at Wed 14:00",
         "Plus. Spent, back at Wed 14:00. Weekly, 100% used, resets Wed 13:00, spent.", "session spent, back Wed 14:00"),
        ([HandAccount.session(100), HandAccount.week(100, resets: HandAccount.date(3, 14, 0))], "Back at Wed 14:00",
         "Plus. Spent, back at Wed 14:00. Weekly, ", "week spent, back Wed 14:00"),
        ([.init(kind: month, used: 100, resets: HandAccount.date(15, 12, 0))], "Back at Mon 15 Dec 12:00",
         "Plus. Spent, back at Mon 15 Dec 12:00. 30 days, 100% used, resets Mon 15 Dec 12:00.", "30 days spent, back Mon 15 Dec 12:00"),
        ([HandAccount.session(100, resets: nil)], "Spent", "Plus. Spent. Session, 100% used.", "session spent"),
        ([HandAccount.session(100), HandAccount.week(100, resets: nil)], "Spent", "Plus. Spent. Weekly, 100% used", "week spent"),
        ([HandAccount.session(100, resets: nil), HandAccount.week(100)], "Spent", "Plus. Spent. Weekly, 100% used", "session spent"),
        ([HandAccount.session(20), HandAccount.week(47)], nil, "Plus. Weekly, ", "53% left this week, 80% this session"),
    ] as [([SentReading.Limit], String?, String, String)])
    func usedUp(limits: [SentReading.Limit], note: String?, spoken: String, battery: String) {
        let now = HandAccount.now(HandAccount.signedIn, [HandAccount.reading(limits, plan: "Plus")])
        #expect(now.note == note.map(AccountNow.Note.warning))
        #expect(now.spoken.hasPrefix(spoken), "\(now.spoken)")
        #expect(now.menuBar.text == battery)
    }

    static let month = Limit.Kind(model: nil, period: .other(seconds: 2_592_000))

    @Test("One model's week at its limit, or a limit under the provider's label, does not use the account up")
    func modelSpent() throws {
        let reading = HandAccount.reading([HandAccount.week(47), .init(kind: .modelWeek("Fable"), used: 100, resets: HandAccount.date(5, 13, 0)),
                                           .init(kind: Limit.Kind(label: "Spark", period: .week), used: 100, resets: HandAccount.date(5, 13, 0))])
        let now = HandAccount.now(HandAccount.signedIn, [reading])
        #expect(try #require(now.reading).usedUp == nil)
        #expect(now.note == nil)
    }

    // MARK: - Which reading

    @Test("The plan and the money are the newest reading's at the moment, and a later one is not said yet")
    func whichReading() {
        let readings = [
            HandAccount.reading(plan: "Plus"),
            HandAccount.reading(at: HandAccount.date(3, 12, 20), [HandAccount.week(48)], plan: "Pro 20x"),
        ]
        let now = HandAccount.now(HandAccount.signedIn, readings)
        #expect(now.plan == "Plus" && now.spend == "No extra usage" && now.reading?.at == HandAccount.read)
        #expect(HandAccount.now(HandAccount.signedIn, readings, at: HandAccount.date(3, 12, 20)).plan == "Pro 20x")
    }
}
