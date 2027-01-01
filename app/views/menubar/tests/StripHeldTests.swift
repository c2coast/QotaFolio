import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The strip from what the app holds, and when its words stop being true, on made-up accounts and worked by hand. It is ten past
/// noon on Mon 2 Mar 2026 UTC. A reading is as in `StripTests`: the week at 47 used, so 53 left, plenty, and where there is a
/// session, that at 62 used, so 38 left, low.
@Suite("The menu bar's strip from what the app holds")
struct StripHeldTests {
    static let noon = StripTests.noon, now = noon + 600
    static let words = TimeWords(timeZone: TimeZone(identifier: "UTC")!, now: now)

    static func account(_ name: String, _ status: Account.Status = .connected) -> Account {
        Account(id: AccountID(name), provider: .openai, name: name, order: 0, status: status, identity: nil)
    }

    static func read(_ name: String, _ limits: [SentReading.Limit], at: Date = noon) -> SentReading { SentReading(account: AccountID(name), at: at, limits: limits) }

    static func strip(_ state: CatalogLoadState, _ accounts: [Account], visible: [Account]? = nil, shows: StripShows = .week, askings: AccountAskings = [:]) -> Strip {
        Strip(of: state, accounts: accounts, visible: visible ?? accounts, readings: [AccountID("Work"): [read("Work", [StripTests.week, StripTests.session])]],
              askings: askings, shows: shows, words: words)
    }

    // MARK: - What the strip is told of the list

    @Test("A list that is being read or cannot be read says so, with accounts in it or none", arguments: [[], [account("Work")]])
    func notRead(accounts: [Account]) {
        #expect(Self.strip(.loading, accounts).tooltip == "Loading remaining quota.")
        #expect(Self.strip(.unreadable, accounts).tooltip == "QotaFolio can't read its saved accounts. Open QotaFolio for details.")
    }

    @Test("A list that is missing or read says that it is empty, that all in it are hidden, or what its accounts have left", arguments: [CatalogLoadState.missing, .loaded])
    func read(state: CatalogLoadState) {
        let work = Self.account("Work")
        #expect(Self.strip(state, []).tooltip == "No accounts configured. Open QotaFolio to add one.")
        #expect(Self.strip(state, [work], visible: []).tooltip == "No accounts are visible. Open Settings to show one.")
        #expect(Self.strip(state, [work]).tooltip == "Work 53% left this week, 38% this session")
    }

    @Test("Each account has its own reading and its own asking, and the choice of week or session is the battery's")
    func whatTheAppHolds() {
        let accounts = [Self.account("Work"), Self.account("Spare")], spare = AccountID("Spare")
        let asked = [spare: Asking(account: spare, at: Self.noon + 300, trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable))]
        let week = Self.strip(.loaded, accounts, askings: asked), session = Self.strip(.loaded, accounts, shows: .session, askings: asked)
        #expect(week.batteries == [Battery(fill: Battery.Fill(left: 53, level: .plenty)), Battery(fill: nil)])
        #expect(session.batteries == [Battery(fill: Battery.Fill(left: 38, level: .low)), Battery(fill: nil)])
        #expect(week.tooltip == "Work 53% left this week, 38% this session\nSpare — no reading at Mon 12:05. The provider could not be reached")
        #expect(session.tooltip == week.tooltip && session.spoken == week.spoken)
    }

    // MARK: - When its words stop being true

    static let week = Limit.Kind.week, session = Limit.Kind(model: nil, period: .session)
    /// A limit that resets so many seconds from now, or one that names no reset.
    static func limit(_ kind: Limit.Kind, in seconds: Double?) -> SentReading.Limit { SentReading.Limit(kind: kind, used: 47, resets: seconds.map { now + $0 }) }
    static let six = ["One", "Two", "Three", "Four", "Five", "Six"]

    struct Row: CustomTestStringConvertible {
        let testDescription: String
        let visible: [Account]
        let readings: AccountReadings
        let seconds: Double?

        init(_ name: String, visible: [Account] = six.map { account($0) }, _ readings: KeyValuePairs<String, [[SentReading.Limit]]>, next seconds: Double?) {
            (testDescription, self.visible, self.seconds) = (name, visible, seconds)
            self.readings = Dictionary(uniqueKeysWithValues: readings.map { name, limits in (AccountID(name), limits.map { read(name, $0) }) })
        }
    }

    static let rows = [
        Row("nothing was read", [:], next: nil),
        Row("no limit names a reset", ["One": [[limit(week, in: nil)]]], next: nil),
        Row("the soonest of an account's limits", ["One": [[limit(week, in: 86_400), limit(session, in: 7_200)]]], next: 7_200),
        Row("the soonest of the accounts'", ["One": [[limit(week, in: 86_400)]], "Two": [[limit(week, in: 3_600)]]], next: 3_600),
        Row("the fifth account's", ["One": [[limit(week, in: 86_400)]], "Five": [[limit(week, in: 3_600)]]], next: 3_600),
        Row("not the sixth's, which has no battery", ["One": [[limit(week, in: 86_400)]], "Six": [[limit(week, in: 3_600)]]], next: 86_400),
        Row("not a hidden account's", visible: [account("One")], ["One": [[limit(week, in: 86_400)]], "Two": [[limit(week, in: 3_600)]]], next: 86_400),
        Row("the newest reading's, and not one before it", ["One": [[limit(week, in: 3_600)], [limit(week, in: 86_400)]]], next: 86_400),
        Row("not one that has passed", ["One": [[limit(session, in: -60), limit(week, in: 86_400)]]], next: 86_400),
        Row("not one at this very instant", ["One": [[limit(session, in: 0), limit(week, in: 86_400)]]], next: 86_400),
        Row("none is ahead", ["One": [[limit(session, in: -60), limit(week, in: 0)]]], next: nil),
        Row("ODD: one of a limit that the batteries never name", ["One": [[limit(.modelWeek("Fable"), in: 3_600), limit(week, in: 86_400)]]], next: 3_600),
        Row("ODD: one of an account that needs a sign-in", visible: [account("One", .needsSignIn(failedRevision: nil))], ["One": [[limit(week, in: 3_600)]]], next: 3_600),
    ]

    @Test(arguments: rows) func `the next reset is`(row: Row) {
        #expect(Strip.nextReset(of: row.visible, readings: row.readings, after: Self.now) == row.seconds.map { Self.now + $0 })
    }
}
