import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// The menu bar's strip on made-up readings, worked by hand. One reading at noon on Mon 2 Mar 2026
/// UTC: the week at 47 used, so 53 left, plenty; and for one account a session at 62 used, so 38
/// left, low.
@Suite("The menu bar's strip")
struct StripTests {
    static let noon = Date(timeIntervalSince1970: 1_772_452_800)

    static let week = SentReading.Limit(kind: .week, used: 47, resets: noon + 3 * 86_400)
    static let session = SentReading.Limit(kind: Limit.Kind(model: nil, period: .session), used: 62, resets: noon + 7_200)

    /// The account ten minutes after noon, read at noon when it has limits, and asked again at 12:05
    /// with no reading when `failed`.
    static func account(_ name: String, _ limits: [SentReading.Limit], status: Account.Status = .connected, failed: Bool = false) -> AccountNow {
        let id = AccountID(name)
        return AccountNow(
            Account(id: id, provider: .openai, name: name, order: 0, status: status, identity: nil),
            readings: limits.isEmpty ? [] : [SentReading(account: id, at: noon, limits: limits)],
            asked: failed ? Asking(account: id, at: noon + 300, trigger: .scheduled, took: .zero, outcome: .noReading(.unavailable)) : nil,
            words: TimeWords(timeZone: TimeZone(identifier: "UTC")!, now: noon + 600))
    }

    @Test("An account with no session says its week alone, and draws its week whichever is chosen", arguments: [false, true])
    func weekOnly(session: Bool) {
        let strip = Strip([Self.account("Spare", [Self.week])], session: session)
        #expect(strip.batteries == [Battery(fill: Battery.Fill(left: 53, level: .plenty))])
        #expect(strip.spoken == "QotaFolio. Spare: 53 percent left this week.")
        #expect(strip.tooltip == "Spare 53% left this week")
    }

    @Test("The week is drawn by default; chosen, an open session is drawn, and the words say both")
    func session() {
        let personal = Self.account("Personal", [Self.week, Self.session])
        #expect(Strip([personal], session: false).batteries == [Battery(fill: Battery.Fill(left: 53, level: .plenty))])
        let strip = Strip([personal], session: true)
        #expect(strip.batteries == [Battery(fill: Battery.Fill(left: 38, level: .low))])
        #expect(strip.spoken == "QotaFolio. Personal: 53 percent left this week, 38 percent this session.")
        #expect(strip.tooltip == "Personal 53% left this week, 38% this session")
    }

    @Test("An account that needs a sign-in is the outline alone, whichever is chosen, though it was read", arguments: [false, true])
    func signedOut(session: Bool) {
        let personal = Self.account("Personal", [Self.week, Self.session])
        let spare = Self.account("Spare", [Self.week, Self.session], status: .needsSignIn(failedRevision: nil))
        let strip = Strip([personal, spare], session: session)
        #expect(strip.batteries.map(\.fill?.left) == [session ? 38 : 53, nil])
        #expect(strip.spoken == "QotaFolio. Personal: 53 percent left this week, 38 percent this session. Spare: needs sign-in.")
        #expect(strip.tooltip == "Personal 53% left this week, 38% this session\nSpare — needs sign-in")
    }

    /// Spare was read at noon and asked again at 12:05 with no reading; Work was asked at 12:05 and
    /// never read. Spare's battery keeps its last fill, and both say why in Kit's words.
    @Test("An account whose newest asking failed says why, with its last fill or the outline")
    func failed() {
        let strip = Strip([Self.account("Spare", [Self.week], failed: true), Self.account("Work", [], failed: true)], session: false)
        #expect(strip.batteries.map(\.fill?.left) == [53, nil])
        #expect(strip.tooltip == """
            Spare 53% left this week, as of Mon 12:00. No reading at Mon 12:05. The provider could not be reached
            Work — no reading at Mon 12:05. The provider could not be reached
            """)
        #expect(strip.spoken == "QotaFolio. Spare: 53 percent left this week, as of Mon 12:00. No reading at Mon 12:05. The provider could not be reached. "
            + "Work: no reading at Mon 12:05. The provider could not be reached.")
    }

    /// Each account is read with the same week, 53 left, so the strip of the first five is worked once and the
    /// words for the rest follow it.
    static let five = (
        spoken: "QotaFolio. One: 53 percent left this week. Two: 53 percent left this week. Three: 53 percent left this week. "
            + "Four: 53 percent left this week. Five: 53 percent left this week.",
        tooltip: "One 53% left this week\nTwo 53% left this week\nThree 53% left this week\nFour 53% left this week\nFive 53% left this week")

    @Test("The first five accounts have a battery, and the words end with how many more are in the panel", arguments: [
        (5, "", ""),
        (6, " 1 more account is in the panel.", "\n1 more in the panel"),
        (7, " 2 more accounts are in the panel.", "\n2 more in the panel"),
        (20, " 15 more accounts are in the panel.", "\n15 more in the panel"),
    ])
    func firstFive(accounts: Int, aloud: String, hover: String) {
        let names = ["One", "Two", "Three", "Four", "Five"] + (6...20).map { "Account \($0)" }
        var made: [String] = []
        let strip = Strip(.filled, visible: Array(names.prefix(accounts)), session: false) { name in
            made.append(name)
            return Self.account(name, [Self.week])
        }
        #expect(strip.batteries == Array(repeating: Battery(fill: Battery.Fill(left: 53, level: .plenty)), count: 5))
        #expect(strip.spoken == Self.five.spoken + aloud)
        #expect(strip.tooltip == Self.five.tooltip + hover)
        #expect(made == ["One", "Two", "Three", "Four", "Five"], "an account with no battery costs no forecast")
    }

    /// The strip is handed the visible accounts, so a hidden one takes no battery and is not one of the rest.
    @Test("Six accounts with one hidden are five batteries, and the words say of no more")
    func oneHidden() {
        let visible = ["One", "Two", "Three", "Four", "Five", "Six"].filter { $0 != "Two" }
        let strip = Strip(.filled, visible: visible, session: false) { Self.account($0, [Self.week]) }
        #expect(strip.batteries.count == 5)
        #expect(strip.tooltip == "One 53% left this week\nThree 53% left this week\nFour 53% left this week\nFive 53% left this week\nSix 53% left this week")
        #expect(strip.spoken == "QotaFolio. One: 53 percent left this week. Three: 53 percent left this week. Four: 53 percent left this week. "
            + "Five: 53 percent left this week. Six: 53 percent left this week.")
    }

    @Test("With no account to draw, the strip is one sentence that says why", arguments: [
        (Strip.List.loading, "Loading remaining quota."),
        (.unreadable, "QotaFolio can't read its saved accounts. Open QotaFolio for details."),
        (.empty, "No accounts configured. Open QotaFolio to add one."),
        (.filled, "No accounts are visible. Open Settings to show one."),
    ])
    func noAccount(list: Strip.List, says: String) {
        let strip = Strip(list, visible: [AccountNow](), session: false) { $0 }
        #expect(strip.batteries.isEmpty)
        #expect(strip.tooltip == says)
        #expect(strip.spoken == "QotaFolio. \(says)")
    }
}
