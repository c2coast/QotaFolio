import Foundation
import Kit
import Testing

/// `qota usage` on made-up accounts, read Wed 3 Dec 2025 at 12:00 UTC: a session at 38 percent,
/// resetting Wed 14:00, which has no verdict, so each line is worked by hand.
struct UsageTextTests {
    static let zone = TimeZone(identifier: "UTC")!
    static let now = Date(timeIntervalSince1970: 1_764_763_200) // Wed 3 Dec 2025 12:00 UTC
    static let words = TimeWords(timeZone: zone, now: now)
    static let session = Limit.Kind(model: nil, period: .session)

    static func account(_ name: String, signIn: Account.Status) -> Account {
        Account(id: AccountID(name), provider: .anthropic, name: name, order: 0, status: signIn, identity: nil)
    }

    static func reading(_ name: String, secondsAgo: TimeInterval) -> SentReading {
        SentReading(account: AccountID(name), at: now.addingTimeInterval(-secondsAgo), limits: [
            .init(kind: session, used: 38, resets: now.addingTimeInterval(2 * 3600)),
        ])
    }

    static func failed(_ name: String, _ why: NoReading) -> Asking {
        Asking(account: AccountID(name), at: now, trigger: .scheduled, took: .seconds(1), outcome: .noReading(why))
    }

    /// The lines of the one account's block, the text's second paragraph.
    static func said(_ account: Account, secondsAgo: TimeInterval = 3600, asked: Asking? = nil) -> [String] {
        let text = UsageText.text([account], readings: [[reading(account.name, secondsAgo: secondsAgo)]],
                                  askings: asked.map { [$0] } ?? [], words: words)
        return text.components(separatedBy: "\n\n")[1].components(separatedBy: "\n")
    }

    @Test(arguments: [
        (59.0, "just now"),
        (3600, "1 h ago"),
        (7500, "2 h 5 min ago"),
        (90000, "1 d ago"),
    ])
    func `a reading's age is said in minutes, hours and days`(seconds: TimeInterval, age: String) {
        #expect(Self.said(Self.account("A", signIn: .connected), secondsAgo: seconds)[0] == "A (Claude), read " + age)
    }

    @Test func `a sign-in lost after an asking that failed for another reason is said with the failure`() {
        let lost = Self.account("A", signIn: .needsSignIn(failedRevision: nil))
        #expect(Self.said(lost, asked: Self.failed("A", .rateLimited)) == [
            "A (Claude), read 1 h ago",
            "  Session, 38% used, resets Wed 14:00.",
            "  No reading at Wed 12:00. The provider asked the app to slow down.",
            "  The account needs a new sign-in.",
        ])
        #expect(Self.said(lost, asked: Self.failed("A", .signInRefused)).suffix(2) == [
            "  No reading at Wed 12:00. The provider refused the sign-in.",
            "  The account needs a new sign-in.",
        ])
    }

    @Test func `a failure that is the lost sign-in says it once`() {
        let lost = Self.account("A", signIn: .needsSignIn(failedRevision: nil))
        #expect(Self.said(lost, asked: Self.failed("A", .needsSignIn)) == [
            "A (Claude), read 1 h ago",
            "  Session, 38% used, resets Wed 14:00.",
            "  No reading at Wed 12:00. The account needs a new sign-in.",
        ])
        #expect(Self.said(lost) == [
            "A (Claude), read 1 h ago",
            "  Session, 38% used, resets Wed 14:00.",
            "  The account needs a new sign-in.",
        ])
    }

    /// Work of the `states` recording, and the fixture `credits-only` of the Codex parser.
    @Test func `an account never read waits, and one whose reading holds no limit says so`() {
        let work = Self.account("Work", signIn: .connected)
        #expect(UsageText.text([work], readings: [], askings: [], words: Self.words).components(separatedBy: "\n\n")[1]
            == "Work (Claude), never read\n  Waiting for the first reading.")
        let credits = SentReading(account: work.id, at: Self.now, limits: [], plan: "Business", credits: .init(count: 50, dollars: 2))
        #expect(UsageText.text([work], readings: [[credits]], askings: [], words: Self.words).components(separatedBy: "\n\n")[1]
            == "Work (Claude · Business), read just now\n  The newest reading holds no limit.")
    }

    // MARK: - The session's account

    /// The accounts' sessions reset at 14:00 on Wed 3 Dec 2025, and their weeks at the times below.
    static func weekly(_ name: String, resetting resets: TimeInterval) -> SentReading {
        SentReading(account: AccountID(name), at: now.addingTimeInterval(-19 * 60), limits: [
            .init(kind: .week, used: 38, resets: now.addingTimeInterval(resets)),
        ])
    }

    static let a = account("Startup", signIn: .connected)
    static let b = account("Other", signIn: .connected)

    func text(_ week: SessionWeek?) -> String {
        UsageText.text([Self.a, Self.b], readings: [[Self.weekly("Startup", resetting: 86_400)], [Self.weekly("Other", resetting: 2 * 86_400)]],
                       askings: [], words: Self.words, sessionWeek: week)
    }

    @Test func `the account whose week matches is marked, and no other`() {
        let heads = text(.resets(ResetTime(Self.now.addingTimeInterval(86_400)))).components(separatedBy: "\n").filter { $0.contains("(Claude)") }
        #expect(heads == ["Startup (Claude), this session's account, read 19 min ago", "Other (Claude), read 19 min ago"])
    }

    @Test func `a hidden account counts in the match and is never marked`() {
        let hidden = Self.account("Hidden", signIn: .connected)
        let week = SessionWeek.resets(ResetTime(Self.now.addingTimeInterval(86_400)))
        // A shown and a hidden account share the week: nothing is marked.
        let shared = UsageText.text([Self.a], readings: [[Self.weekly("Startup", resetting: 86_400)], [Self.weekly("Hidden", resetting: 86_400)]],
                                    askings: [], words: Self.words, sessionWeek: week, hidden: [hidden])
        #expect(!shared.contains("this session's account"))
        // A hidden account alone matches: nothing shown is marked.
        let alone = UsageText.text([Self.a], readings: [[Self.weekly("Startup", resetting: 2 * 86_400)], [Self.weekly("Hidden", resetting: 86_400)]],
                                   askings: [], words: Self.words, sessionWeek: week, hidden: [hidden])
        #expect(!alone.contains("this session's account"))
    }

    @Test func `the text is as it was when no week is given, when none matches, and when two do`() {
        let plain = text(nil)
        #expect(!plain.contains("this session's account"))
        #expect(text(.noWeek) == plain)
        #expect(text(.unknown) == plain)
        #expect(text(.resets(ResetTime(Self.now))) == plain)
        let twins = UsageText.text([Self.a, Self.b], readings: [[Self.weekly("Startup", resetting: 86_400)], [Self.weekly("Other", resetting: 86_401)]],
                                   askings: [], words: Self.words, sessionWeek: .resets(ResetTime(Self.now.addingTimeInterval(86_400))))
        #expect(!twins.contains("this session's account"))
    }
}
