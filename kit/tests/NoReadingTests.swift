import Foundation
import Kit
import Testing

/// What the app says of an account whose newest asking brought no reading, on the made-up account of
/// `HandAccount`, worked by hand: read at 12:00, asked again at 12:05 for no reading, said at 12:10.
@Suite("No reading, with its reason")
struct NoReadingTests {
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

    /// The reasons that an account that is signed in says. A connected account whose asking needed a
    /// new sign-in has signed in since (`CorrectionsTests`).
    static let whileSignedIn = reasons.filter { $0.0 != .needsSignIn }

    @Test("With a reading before it, the last reading stays with its time, and the sentence says why", arguments: whileSignedIn)
    func afterAReading(reason: NoReading, why: String) throws {
        let now = HandAccount.now(asked: HandAccount.failed(reason)), read = try #require(now.reading)
        #expect(now.standing == .failed(.init(reason: reason, at: HandAccount.asked, sentence: "No reading at Wed 12:05. \(why).")))
        #expect(read.words == "Wed 12:00")
        #expect(read.rows.map(\.spoken) == ["Weekly, 47% used, resets Fri 13:00, lasts with about 34% left."])
        #expect(now.menuBar == AccountNow.MenuBar(
            fill: .init(limit: .week, left: 53, level: .plenty),
            text: "53% left this week, as of Wed 12:00. No reading at Wed 12:05. \(why)",
            spoken: "53 percent left this week, as of Wed 12:00. No reading at Wed 12:05. \(why)"))
    }

    @Test("With no reading at all, the sentence is all there is", arguments: whileSignedIn)
    func withNoReading(reason: NoReading, why: String) {
        let now = HandAccount.now(HandAccount.signedIn, [], asked: HandAccount.failed(reason))
        #expect(now.account == HandAccount.signedIn)
        #expect(now.standing == .failed(.init(reason: reason, at: HandAccount.asked, sentence: "No reading at Wed 12:05. \(why).")))
        #expect(now.reading == nil)
        #expect(now.menuBar == AccountNow.MenuBar(fill: nil, text: "no reading at Wed 12:05. \(why)", spoken: "no reading at Wed 12:05. \(why)"))
    }

    @Test("While the account needs a sign-in, every reason is said beside it, and the last reading stays with its time", arguments: reasons)
    func whileSignedOut(reason: NoReading, why: String) throws {
        let now = HandAccount.now(HandAccount.signedOut, asked: HandAccount.failed(reason)), read = try #require(now.reading)
        #expect(now.standing == .needsSignIn(.init(reason: reason, at: HandAccount.asked, sentence: "No reading at Wed 12:05. \(why).")))
        #expect(now.sentences.first == "No reading at Wed 12:05. \(why).")
        #expect(read.words == "Wed 12:00")
        #expect(read.rows.map(\.spoken) == ["Weekly, 47% used, resets Fri 13:00, lasts with about 34% left."])
    }

    @Test("A reading after the failed asking clears it")
    func aLaterReadingClears() {
        let now = HandAccount.now(HandAccount.signedIn, [HandAccount.reading(), HandAccount.reading(at: HandAccount.date(3, 12, 8))],
                                  asked: HandAccount.failed(.unavailable))
        #expect(now.standing == .read)
        #expect(now.reading?.words == "Wed 12:08")
        #expect(now.menuBar.text == "53% left this week")
    }

    @Test("A newest asking that came back with a reading says nothing of a failure")
    func aReadingAsking() {
        let asked = Asking(account: HandAccount.signedIn.id, at: HandAccount.read, trigger: .scheduled, took: .seconds(1), outcome: .reading(HandAccount.reading()))
        #expect(HandAccount.now(asked: asked).standing == .read)
        #expect(HandAccount.now(HandAccount.signedIn, [], asked: asked).standing == .waiting)
    }

    @Test("A failed asking after the moment is not said yet")
    func afterTheMoment() {
        let early = HandAccount.date(3, 12, 3)
        #expect(HandAccount.now(asked: HandAccount.failed(.unavailable), at: early).standing == .read)
        #expect(HandAccount.now(HandAccount.signedIn, [], asked: HandAccount.failed(.unavailable), at: early).standing == .waiting)
    }

    @Test("The time is said by the time words: on a 12-hour clock, and with its date a week on")
    func timeWords() {
        let twelve = AccountNow(HandAccount.signedIn, readings: [], asked: HandAccount.failed(.rateLimited), words: HandAccount.words(twelveHour: true))
        #expect(twelve.sentences == ["No reading at Wed 12:05 PM. The provider asked the app to slow down."])
        let later = HandAccount.now(asked: HandAccount.failed(.signInRefused), at: HandAccount.date(10, 9, 0))
        #expect(later.sentences == ["No reading at Wed 3 Dec 12:05. The provider refused the sign-in."])
        #expect(later.reading?.words == "Wed 3 Dec 12:00")
    }
}
