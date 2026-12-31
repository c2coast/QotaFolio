import Kit
@testable import QotaFolioKit
import SwiftUI
import Testing

/// What the panel's footer offers and says, with an account and with none. The time is worked out by hand: the moment is Thu 17
/// December 2026, 14:10 UTC, on a clock of twenty-four hours.
@Suite("The panel's footer")
struct FooterWordsTests {
    static let work = AccountID("work"), home = AccountID("home")
    /// Thu 17 December 2026, 14:10 UTC, and some minutes before it.
    static func before(_ minutes: Double) -> Date { Date(timeIntervalSince1970: 1_797_516_600 - minutes * 60) }
    static let words = TimeWords(timeZone: TimeZone(identifier: "UTC")!, now: before(0))

    static func reading(_ account: AccountID, _ minutes: Double) -> SentReading { SentReading(account: account, at: before(minutes), limits: []) }

    @Test("With an account the footer has the plus and Compact Cards, and with none neither")
    func offers() {
        let cards = FooterWords(hasAccount: true), none = FooterWords(hasAccount: false)
        #expect(cards.offersAdd && cards.offersCompactCards)
        #expect(!none.offersAdd && !none.offersCompactCards)
    }

    @Test("The tip of the dots names what the menu holds, and aloud it begins with More")
    func menu() {
        #expect(FooterWords(hasAccount: true).menu == "Refresh, Compact Cards, Settings, Quit")
        #expect(FooterWords(hasAccount: true).menuAloud == "More: Refresh, Compact Cards, Settings, Quit")
        #expect(FooterWords(hasAccount: false).menu == "Refresh, Settings, Quit")
        #expect(FooterWords(hasAccount: false).menuAloud == "More: Refresh, Settings, Quit")
    }

    @Test("The menu's first item is Refresh Now, and Refreshing while one runs")
    func refresh() {
        #expect(FooterWords.refresh(isRunning: false) == "Refresh Now")
        #expect(FooterWords.refresh(isRunning: true) == "Refreshing…")
    }

    @Test("Refresh can be chosen when there is an account and none runs, so also in the seconds after one ended")
    @MainActor func refreshIsLive() {
        let accounts = HeldAccounts(1)
        #expect(accounts.canRefresh(hasAccount: true) && !accounts.canRefresh(hasAccount: false))
        accounts.manualRefresh = .inProgress(id: 1)
        #expect(!accounts.canRefresh(hasAccount: true))
        accounts.manualRefresh = .completed(id: 1, read: [])
        #expect(accounts.canRefresh(hasAccount: true))
    }

    // MARK: - Updated

    @Test("The time is the newest last reading of all, and there is none before the first reading")
    func updated() {
        #expect(FooterWords.updated([:], in: Self.words) == nil)
        #expect(FooterWords.updated([Self.work: []], in: Self.words) == nil)
        let one = FooterWords.updated([Self.work: [Self.reading(Self.work, 60), Self.reading(Self.work, 5)], Self.home: []], in: Self.words)
        #expect(one == FooterWords.Updated(drawn: "Updated Thu 14:05", aloud: "Readings updated at Thu 14:05"))
    }

    /// Work was read at 13:13 and Home at 14:05. The footer is handed the store's readings, which hold those of a hidden account,
    /// and nothing tells it that Home is hidden.
    @Test("Odd: the time can be that of a hidden account, which no card shows")
    func updatedOfAHiddenAccount() {
        let readings = [Self.work: [Self.reading(Self.work, 57)], Self.home: [Self.reading(Self.home, 5)]]
        #expect(FooterWords.updated(readings, in: Self.words)?.drawn == "Updated Thu 14:05")
    }

    @Test("A reading of seven days ago or more has its date")
    func updatedLongAgo() {
        #expect(FooterWords.updated([Self.work: [Self.reading(Self.work, 7 * 24 * 60)]], in: Self.words)?.drawn == "Updated Thu 10 Dec 14:10")
    }

    // MARK: - The plus

    static let full = "QotaFolio holds 20 accounts. Remove one before you add another."

    /// What the footer shows of "+" for a list with `count` accounts and `pending` more on their way, and with a sign-in open or not.
    @MainActor static func plus(_ count: Int, pending: Int = 0, signInIsOpen: Bool = false) -> (isLive: Bool, tip: String) {
        let accounts = HeldAccounts(count)
        accounts.pendingReservationCount = pending
        if signInIsOpen { accounts.activeFlow = .naming }
        let adding = AccountPresses(list: accounts, signIns: accounts, visibility: accounts).adding
        return (adding.mayBegin, FooterWords.add(fullListReason: adding.fullListReason))
    }

    @Test("The plus is live while the list has room, and dimmed with its reason when it is full")
    @MainActor func plusByRoom() {
        #expect(Self.plus(19) == (true, "Add an account (⌘N)"))
        #expect(Self.plus(20) == (false, Self.full))
    }

    @Test("Odd: while a sign-in is open the plus is dimmed, and its tip offers it all the same")
    @MainActor func plusWhileASignInIsOpen() {
        #expect(Self.plus(3, signInIsOpen: true) == (false, "Add an account (⌘N)"))
    }

    @Test("Odd: with 19 accounts and one that is being added on Settings, the plus says that the list holds 20")
    @MainActor func plusWhileTheTwentiethIsAdded() {
        #expect(Self.plus(19, pending: 1, signInIsOpen: true) == (false, Self.full))
    }
}
