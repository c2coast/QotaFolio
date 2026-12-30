import Foundation
import Kit
import Testing

/// The cases in which the card, the menu bar and VoiceOver used to disagree about one account, each by
/// what a person now sees or hears. The made-up account is `HandAccount`'s, worked by hand.
@Suite("One account, said one way")
struct CorrectionsTests {
    static let kept = "Weekly, 47% used, resets Fri 13:00, lasts with about 34% left."

    /// The session read 100 at 12:00 and resets at 14:00.
    static let usedUp = [HandAccount.reading([HandAccount.week(47), HandAccount.session(100)])]

    @Test("A used-up account's header stops saying when it is back once that time has come")
    func backAtHasPassed() {
        let before = HandAccount.now(HandAccount.signedIn, Self.usedUp, at: HandAccount.date(3, 13, 59))
        #expect(before.note == .warning("Back at Wed 14:00"))
        let after = HandAccount.now(HandAccount.signedIn, Self.usedUp, at: HandAccount.date(3, 14, 0))
        #expect(after.note == nil)
        #expect(after.spoken == "\(Self.kept) Session, reset Wed 14:00, not read since.")
        // Signed out since, for days: the header says how old the numbers are.
        let signedOut = HandAccount.now(HandAccount.signedOut, Self.usedUp, at: HandAccount.date(4, 9, 0))
        #expect(signedOut.note == .readAt("As of Wed 12:00"))
        #expect(!signedOut.spoken.contains("Spent"))
    }

    /// The fixture `other-length` of the Codex parser: 3 percent used of a limit of thirty days.
    @Test("An account whose only limit is of another length has its battery")
    func otherLength() {
        let month = Limit.Kind(model: nil, period: .other(seconds: 2_592_000))
        let now = HandAccount.now(HandAccount.signedIn, [HandAccount.reading([.init(kind: month, used: 3, resets: HandAccount.date(25, 12, 0))])])
        #expect(now.menuBar == AccountNow.MenuBar(fill: .init(limit: month, left: 97, level: .plenty), text: "97% left until it resets",
                                                  spoken: "97 percent left until it resets"))
    }

    /// The fixture `credits-only` of the Codex parser: 50 credits at four cents each, and no limit.
    @Test("An account with credits and no limit says so, with its credits, and waits for nothing")
    func creditsAlone() {
        let now = HandAccount.now(HandAccount.signedIn, [HandAccount.reading([], plan: "Business", credits: .init(count: 50, dollars: 2))])
        #expect(now.sentences == ["The newest reading holds no limit."])
        #expect(now.spend == "50 credits ($2.00)")
        #expect(now.plan == "Business")
    }

    @Test("After a new sign-in the card stops saying the account needs one")
    func signedInAgain() {
        let again = HandAccount.now(asked: HandAccount.failed(.needsSignIn))
        #expect(again.standing == .read)
        #expect(again.spoken == Self.kept)
        #expect(again.menuBar.text == "53% left this week")
        #expect(HandAccount.now(HandAccount.signedIn, [], asked: HandAccount.failed(.needsSignIn)).sentences == ["Waiting for the first reading."])
    }

    /// The provider refused a sign-in that had just been renewed. The account stays connected, and the
    /// app asks on, so no new sign-in clears it and the numbers stand still.
    @Test("A signed-in account whose sign-in the provider keeps refusing still says so, and how old its numbers are")
    func refusedWhileSignedIn() {
        let now = HandAccount.now(asked: HandAccount.failed(.signInRefused))
        #expect(now.sentences == ["No reading at Wed 12:05. The provider refused the sign-in."])
        #expect(now.note == .readAt("As of Wed 12:00"))
    }

    @Test("An account that needs a sign-in has the empty outline in the menu bar, however the app found out",
          arguments: [nil, HandAccount.failed(.needsSignIn), HandAccount.failed(.unavailable)] as [Asking?])
    func signedOutBattery(asked: Asking?) {
        let now = HandAccount.now(HandAccount.signedOut, asked: asked)
        #expect(now.menuBar == AccountNow.MenuBar(fill: nil, text: "needs sign-in", spoken: "needs sign-in"))
        #expect(now.reading?.rows.map(\.spoken) == [Self.kept])
    }

    @Test("An account that needs a sign-in, and could not be reached, says both")
    func both() {
        let now = HandAccount.now(HandAccount.signedOut, asked: HandAccount.failed(.unavailable))
        #expect(now.sentences == ["No reading at Wed 12:05. The provider could not be reached.", "Needs sign-in."])
        #expect(now.step == .signIn)
    }

    @Test("Between 99 and 100 percent an account is not called used up")
    func almost() {
        let almost = HandAccount.now(HandAccount.signedIn, [HandAccount.reading([HandAccount.session(99.5)])])
        #expect(almost.note == nil)
        #expect(almost.spoken == "Session, 99% used, resets Wed 14:00.")
        #expect(almost.menuBar.text == "1% left this session")
    }

    @Test("A used-up account that could not be reached says when it is back, and how old its numbers are to VoiceOver")
    func usedUpAndOld() {
        let now = HandAccount.now(HandAccount.signedIn, Self.usedUp, asked: HandAccount.failed(.unavailable))
        #expect(now.note == .warning("Back at Wed 14:00"))
        #expect(now.spoken == "Spent, back at Wed 14:00. \(Self.kept) Session, 100% used, resets Wed 14:00. "
            + "No reading at Wed 12:05. The provider could not be reached. Numbers as of Wed 12:00.")
    }

    /// Its session resets at 14:00, or at a time the provider did not name, and either way nothing can
    /// be used before a sign-in.
    @Test("A used-up account that needs a sign-in is not said to come back: it says how old its numbers are", arguments: [
        (HandAccount.session(100), "Session, 100% used, resets Wed 14:00."),
        (HandAccount.session(100, resets: nil), "Session, 100% used."),
    ])
    func usedUpAndSignedOut(session: SentReading.Limit, row: String) {
        let now = HandAccount.now(HandAccount.signedOut, [HandAccount.reading([HandAccount.week(47), session])])
        #expect(now.note == .readAt("As of Wed 12:00"))
        #expect(now.spoken == "\(Self.kept) \(row) Needs sign-in. Numbers as of Wed 12:00.")
    }
}
