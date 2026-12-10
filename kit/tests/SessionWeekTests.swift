import Foundation
import Kit
import Testing

/// What a session's limits say of its week, and which accounts that week falls on. Every expected value is worked
/// out by hand. 2026-12-13T10:00:00Z is 1 797 156 000 s since 1970: 10 December 14:32:05 is 1 796 913 125, three
/// days on is 259 200 s more, and 14:32:05 back to 10:00:00 is 16 325 s.
struct SessionWeekTests {
    static let ten = Date(timeIntervalSince1970: 1_797_156_000)
    static let week = ResetTime(ten)

    static func post(_ limits: String?) throws -> SessionSaid {
        let json = #"{"session": {"id": "s"\#(limits.map { ", \"limits\": " + $0 } ?? "")}, "agents": []}"#
        return try JSONDecoder().decode(SessionPost.self, from: Data(json.utf8)).session
    }

    @Test func `a post with limits decodes them, and one without decodes as before`() throws {
        let with = try Self.post(#"[{"kind": "five_hour", "resetsAt": "2026-12-10T16:00:00.000Z"}, {"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}, {"kind": "spend_limit", "resetsAt": "2026-12-31T00:00:00Z"}]"#)
        #expect(with.limits?.map(\.kind) == ["five_hour", "seven_day", "spend_limit"])
        #expect(with.limits?[1].resetsAt == Self.ten)
        #expect(with.limits?[0].resetsAt == Date(timeIntervalSince1970: 1_796_918_400))
        #expect(try Self.post(nil).limits == nil)
    }

    @Test(arguments: [
        #"[{"kind": "seven_day", "resetsAt": "1969-12-31T23:59:59Z"}]"#,
        #"[{"kind": "seven_day", "resetsAt": "2100-01-01T00:00:01Z"}]"#,
        #"[{"kind": "seven_day", "resetsAt": "2026-13-45"}]"#,
        #"[{"kind": "seven_day", "resetsAt": 1797156000}]"#,
        #"[{"kind": "seven_day"}]"#,
    ])
    func `a reset that is not a time from 1970 to 2100 is refused`(limit: String) {
        #expect(throws: DecodingError.self) { try Self.post(limit) }
    }

    @Test func `the week of a session is unknown, none, or a time, each from its own post`() throws {
        #expect(SessionWeek(try Self.post(nil).limits) == .unknown)
        #expect(SessionWeek(try Self.post("[]").limits) == .unknown)
        #expect(SessionWeek(try Self.post(#"[{"kind": "five_hour", "resetsAt": "2026-12-10T16:00:00.000Z"}]"#).limits) == .noWeek)
        #expect(SessionWeek(try Self.post(#"[{"kind": "five_hour", "resetsAt": "2026-12-10T16:00:00.000Z"}, {"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}]"#).limits) == .resets(Self.week))
    }

    @Test func `the word of a week reads back, and a value that is not a time is no week`() {
        #expect(SessionWeek.resets(Self.week).word == "2026-12-13T10:00:00Z")
        #expect(SessionWeek.unknown.word == "unknown")
        #expect(SessionWeek.noWeek.word == "none")
        #expect(SessionWeek(environment: "2026-12-13T10:00:00.000Z") == .resets(Self.week))
        #expect(SessionWeek(environment: "2026-12-13T10:00:00Z") == .resets(Self.week))
        #expect(SessionWeek(environment: "tomorrow") == nil)
        #expect(SessionWeek(environment: "") == nil)
        #expect(SessionWeek(environment: nil) == nil)
    }

    // MARK: - The accounts a week falls on

    static func account(_ id: String, _ provider: Provider = .anthropic, status: Account.Status = .connected) -> Account {
        Account(id: AccountID(id), provider: provider, name: id, order: 0, status: status, identity: nil)
    }

    /// A reading whose week resets `seconds` after the ten o'clock.
    static func reading(_ id: String, weekAfter seconds: TimeInterval?) -> Reading {
        Reading(account: AccountID(id), at: Date(timeIntervalSince1970: 1_796_913_125), limits: [
            Limit(kind: .week, used: Percent(basisPoints: 4000)!, resets: seconds.map { ResetTime(ten.addingTimeInterval($0)) }),
        ])
    }

    static func ids(_ week: SessionWeek, _ accounts: [Account], _ newest: [Reading]) -> [String] {
        SessionAccounts.falling(on: week, among: accounts, newest: newest).map(\.name)
    }

    @Test func `one account whose week resets then is the session's account`() {
        let accounts = [Self.account("A"), Self.account("B")]
        let newest = [Self.reading("A", weekAfter: 0), Self.reading("B", weekAfter: 86_400)]
        #expect(Self.ids(.resets(Self.week), accounts, newest) == ["A"])
        #expect(SessionAccounts.account(on: .resets(Self.week), among: accounts, newest: newest)?.name == "A")
    }

    @Test func `two accounts that share a reset time both fall, and none is the session's account`() {
        let accounts = [Self.account("A"), Self.account("B")]
        let newest = [Self.reading("A", weekAfter: 0), Self.reading("B", weekAfter: 0)]
        #expect(Self.ids(.resets(Self.week), accounts, newest) == ["A", "B"])
        #expect(SessionAccounts.account(on: .resets(Self.week), among: accounts, newest: newest) == nil)
    }

    @Test func `no account whose week resets then gives none, and a week of none gives none`() {
        let accounts = [Self.account("A"), Self.account("B")]
        let newest = [Self.reading("A", weekAfter: 3600), Self.reading("B", weekAfter: nil)]
        #expect(Self.ids(.resets(Self.week), accounts, newest) == [])
        #expect(Self.ids(.noWeek, accounts, [Self.reading("A", weekAfter: 0)]) == [])
        #expect(SessionAccounts.account(on: .noWeek, among: accounts, newest: newest) == nil)
    }

    @Test func `an unknown week falls on every account of Claude, even one with no reading, and is no session's account, even when there is one`() {
        let accounts = [Self.account("A"), Self.account("B")]
        #expect(Self.ids(.unknown, accounts, [Self.reading("A", weekAfter: 0)]) == ["A", "B"])
        #expect(SessionAccounts.account(on: .unknown, among: accounts, newest: []) == nil)
        #expect(SessionAccounts.account(on: .unknown, among: [Self.account("A")], newest: []) == nil)
    }

    @Test func `two times a second apart are one time`() {
        let accounts = [Self.account("A")]
        #expect(Self.ids(.resets(Self.week), accounts, [Self.reading("A", weekAfter: 1)]) == ["A"])
        #expect(Self.ids(.resets(Self.week), accounts, [Self.reading("A", weekAfter: -29)]) == ["A"])
        #expect(Self.ids(.resets(Self.week), accounts, [Self.reading("A", weekAfter: 31)]) == [])
    }

    @Test func `an account of another provider, or one signed out, is never matched`() {
        let accounts = [Self.account("A", .openai), Self.account("B", status: .needsSignIn(failedRevision: nil)), Self.account("C")]
        let newest = ["A", "B", "C"].map { Self.reading($0, weekAfter: 0) }
        #expect(Self.ids(.resets(Self.week), accounts, newest) == ["C"])
        #expect(Self.ids(.unknown, accounts, newest) == ["C"])
    }
}
