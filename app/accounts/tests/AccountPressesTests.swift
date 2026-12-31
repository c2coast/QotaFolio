import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a person does to an account, and what the press gives back, on the real list, vault, polling and coordinator. Each
/// sentence is written by hand as the panel and Settings say it.
@MainActor
@Suite("What a person does to an account")
struct AccountPressesTests {
    static let (work, home, spare) = (SignInBench.work, SignInBench.home, Bench.spare)
    static let stranger = Bench.gone

    /// The hidden accounts, kept as long as the test runs.
    final class Hidden: AccountVisibilityControlling {
        var ids: Set<AccountID>
        init(_ ids: Set<AccountID> = []) { self.ids = ids }
        func isVisible(_ accountID: AccountID) -> Bool { !ids.contains(accountID) }
        func setVisible(_ visible: Bool, for accountID: AccountID) {
            if visible { ids.remove(accountID) } else { ids.insert(accountID) }
        }
    }

    static func account(_ id: AccountID, _ name: String, order: Int) -> Account {
        Account(id: id, provider: .anthropic, name: name, order: order, status: .connected, identity: nil)
    }

    /// The app with Work, Home and Spare, in that order.
    static func three() async throws -> SignInBench {
        try await SignInBench(holding: [account(work, "Work", order: 0), account(home, "Home", order: 1), account(spare, "Spare", order: 2)])
    }

    /// The app with this many accounts.
    static func holding(_ count: Int) async throws -> SignInBench {
        try await SignInBench(holding: (0..<count).map { account(AccountID(UUID().uuidString), "Account \($0)", order: $0) })
    }

    static func presses(_ bench: SignInBench, hidden: Hidden = Hidden()) -> AccountPresses {
        AccountPresses(list: bench.catalog, signIns: bench.coordinator, visibility: hidden)
    }

    /// What can stand in the way of a press.
    nonisolated enum InTheWay: Sendable {
        case theQuit, aSignIn, anUnreadableList
    }

    static func put(_ obstacle: InTheWay, before bench: SignInBench) async throws {
        switch obstacle {
        case .theQuit:
            await bench.coordinator.beginOrdinaryShutdown()
        case .aSignIn:
            bench.coordinator.beginAddFlow()
        case .anUnreadableList:
            // A write that fails leaves the list as the store has it, and unreadable.
            try bench.recorder.close()
            bench.catalog.reorder([home, work, spare])
            await bench.catalog.drainPendingCommits()
            #expect(bench.catalog.loadState == .unreadable && bench.catalog.accounts.map(\.name) == ["Work", "Home", "Spare"])
        }
    }

    /// The presses on a list that holds the bench's accounts, reads, and declines every change without a word.
    static func pressesOnAListThatDeclines(_ bench: SignInBench) -> AccountPresses {
        let list = LoadedList(accounts: bench.catalog.accounts)
        let alerts = AlertDeliverer(store: bench.store, catalog: list, preferences: AlertPreferences(defaults: bench.mac.defaults),
                                    center: bench.mac.alerts, clock: AppClock(saying: Polls.moment, at: Polls.moment), defaults: bench.mac.defaults)
        let coordinator = AccountLifecycleCoordinator(
            catalog: list, store: bench.store, vault: bench.vault,
            removed: RemovedAccounts(catalog: list, store: nil, files: .left(bench.mac.group, earlier: bench.mac.older), alerts: alerts, log: bench.mac.log),
            makeSignInFlow: { [signIns = bench.mac.signIns] _ in signIns.next() },
            browser: PrintingBrowser(say: { _ in }), monotonic: bench.clock, log: Unheard(),
            makeIdentitySource: { [provider = bench.provider] _ in provider })
        return AccountPresses(list: list, signIns: coordinator, visibility: Hidden())
    }

    // MARK: - Sign in again

    @Test("A sign-in that starts again gives back nothing, and its first step is on screen")
    func reconnect() async throws {
        let bench = try await Self.three()
        let signIn = ScriptedSignIn.granting("new", waits: true)
        bench.mac.signIns.append(signIn)
        #expect(Self.presses(bench).reconnect(Self.work) == nil)
        #expect(bench.coordinator.activeFlow == .starting)
        bench.escape()
        signIn.letGo()
        await bench.settled()
        await bench.quit()
    }

    @Test("A sign-in that does not start again says why", arguments: [
        (InTheWay.theQuit, "Reconnecting did not start. QotaFolio is finishing quitting, and nothing is being deleted."),
        (.aSignIn, "Reconnecting did not start. QotaFolio was already signing in to an account."),
        (.anUnreadableList, "Reconnecting did not start. QotaFolio cannot read your account list right now."),
    ])
    func reconnectRefused(_ obstacle: InTheWay, _ sentence: String) async throws {
        let bench = try await Self.three()
        try await Self.put(obstacle, before: bench)
        #expect(Self.presses(bench).reconnect(Self.work) == sentence)
        await bench.quit()
    }

    /// The Health list drops the sentence, and the press must still start nothing.
    @Test("An account that is gone does not sign in again, and says so")
    func reconnectGone() async throws {
        let bench = try await Self.three()
        #expect(Self.presses(bench).reconnect(Self.stranger) == "Reconnecting did not start. This account is no longer in your list.")
        #expect(bench.coordinator.activeFlow == nil)
        await bench.quit()
    }

    // MARK: - Remove

    @Test("A removal gives back nothing, and the account is off the list. A second one says that it is gone")
    func remove() async throws {
        let bench = try await Self.three()
        #expect(Self.presses(bench).remove(Self.home) == nil)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Spare"])
        #expect(Self.presses(bench).remove(Self.home) == "This account is no longer in your list.")
        await bench.quit()
    }

    @Test("A removal that does not happen says why, and the account stays", arguments: [
        (InTheWay.theQuit, "This account was not removed. QotaFolio is finishing quitting, and nothing is being deleted."),
        (.anUnreadableList, "QotaFolio cannot read your account list right now. This account was not removed."),
    ])
    func removeRefused(_ obstacle: InTheWay, _ sentence: String) async throws {
        let bench = try await Self.three()
        try await Self.put(obstacle, before: bench)
        #expect(Self.presses(bench).remove(Self.work) == sentence)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Home", "Spare"])
        await bench.quit()
    }

    /// The one refusal that comes after the list was asked. The real list declines only what it cannot read, so this one is
    /// written by hand.
    @Test("A list that keeps the account, or its name, is read back and not believed")
    func aListThatDeclines() async throws {
        let bench = try await Self.three()
        let presses = Self.pressesOnAListThatDeclines(bench)
        #expect(presses.remove(Self.work) == "QotaFolio could not remove this account. It is still in your list.")
        #expect(presses.rename(try bench.account(Self.work), to: "Office")
            == .refused("QotaFolio could not change this name. The account still uses its old name."))
        await bench.quit()
    }

    // MARK: - Rename

    @Test("A rename gives back the new name without the spaces round it, and the list has it")
    func rename() async throws {
        let bench = try await Self.three()
        #expect(Self.presses(bench).rename(try bench.account(Self.work), to: "  Office ") == .renamed(to: "Office"))
        #expect(bench.catalog.accounts.map(\.name) == ["Office", "Home", "Spare"])
        await bench.quit()
    }

    /// Settings returns here before it clears an earlier refusal and says "Renamed to", and the panel closes its question.
    @Test("An empty name and the same name are nothing to do, which is neither a rename nor a refusal", arguments: ["", "   ", "Work", " Work "],
          [false, true])
    func nothingToRename(_ name: String, isUnreadable: Bool) async throws {
        let bench = try await Self.three()
        if isUnreadable { try await Self.put(.anUnreadableList, before: bench) }
        #expect(Self.presses(bench).rename(try bench.account(Self.work), to: name) == .nothingToDo)
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Home", "Spare"])
        await bench.quit()
    }

    /// Settings keeps the account as it was when its alert opened, and the panel can rename it meanwhile.
    @Test("The name is the same when it is the one that he was asked about")
    func renamedMeanwhile() async throws {
        let bench = try await Self.three()
        let asked = try bench.account(Self.work)
        bench.catalog.rename(Self.work, to: "Office")
        #expect(Self.presses(bench).rename(asked, to: "Work") == .nothingToDo)
        #expect(Self.presses(bench).rename(asked, to: "Office") == .renamed(to: "Office"))
        await bench.quit()
    }

    @Test("A list that cannot be read keeps the old name, and says that it cannot be read")
    func renameUnreadable() async throws {
        let bench = try await Self.three()
        try await Self.put(.anUnreadableList, before: bench)
        #expect(Self.presses(bench).rename(try bench.account(Self.work), to: "Office")
            == .refused("QotaFolio cannot read your account list right now. The name was not changed."))
        await bench.quit()
    }

    // MARK: - Move

    @Test("A move is worked out and the list stands as it was, until it is written")
    func move() async throws {
        let bench = try await Self.three()
        let presses = Self.presses(bench, hidden: Hidden([Self.home]))
        let move = try #require(presses.move(Self.spare, .up, among: [Self.work, Self.spare]))
        #expect(bench.catalog.accounts.map(\.name) == ["Work", "Home", "Spare"])
        presses.write(move)
        #expect(bench.catalog.accounts.map(\.name) == ["Spare", "Home", "Work"])
        await bench.quit()
    }

    // MARK: - What a menu offers

    @Test("A sign-in on screen and a list that cannot be read reach the items of a menu")
    func items() async throws {
        let bench = try await Self.three()
        let presses = Self.presses(bench)
        #expect(presses.items(at: 1, of: 3) == AccountItems(place: 1, count: 3, listIsUnreadable: false, signInIsOpen: false))
        try await Self.put(.aSignIn, before: bench)
        #expect(presses.items(at: 0, of: 2) == AccountItems(place: 0, count: 2, listIsUnreadable: false, signInIsOpen: true))
        bench.escape()
        try await Self.put(.anUnreadableList, before: bench)
        #expect(presses.items(at: 1, of: 3) == AccountItems(place: 1, count: 3, listIsUnreadable: true, signInIsOpen: false))
        await bench.quit()
    }

    // MARK: - Hide

    static let onlyVisible = "This is the only visible account. Show another account first, then hide this one."

    @Test("Accounts are hidden until one is left, which stays and says why")
    func hide() async throws {
        let bench = try await Self.three()
        let hidden = Hidden()
        let presses = Self.presses(bench, hidden: hidden)
        #expect(presses.setShown(false, Self.work) == nil && presses.setShown(false, Self.spare) == nil)
        #expect(hidden.ids == [Self.work, Self.spare])
        #expect(presses.hidingRefusal(of: Self.home) == Self.onlyVisible)
        #expect(presses.setShown(false, Self.home) == Self.onlyVisible)
        #expect(hidden.ids == [Self.work, Self.spare])
        // Showing one is never refused, and then the other may go.
        #expect(presses.setShown(true, Self.work) == nil)
        #expect(presses.hidingRefusal(of: Self.home) == nil)
        #expect(presses.setShown(false, Self.home) == nil)
        #expect(hidden.ids == [Self.home, Self.spare])
        await bench.quit()
    }

    @Test("An account that is hidden already has nothing to refuse, though one alone is visible")
    func hiddenAlready() async throws {
        let bench = try await Self.three()
        let presses = Self.presses(bench, hidden: Hidden([Self.work, Self.spare]))
        #expect(presses.hidingRefusal(of: Self.work) == nil && presses.setShown(false, Self.work) == nil)
        #expect(presses.hidingRefusal(of: Self.home) == Self.onlyVisible)
        await bench.quit()
    }

    // MARK: - Add

    static let full = "QotaFolio holds 20 accounts. Remove one before you add another."

    @Test("An add may begin on a list with room, and not while a sign-in is open")
    func add() async throws {
        let bench = try await Self.holding(19)
        let presses = Self.presses(bench)
        #expect(presses.adding == .init(mayBegin: true, fullListReason: nil))
        presses.add()
        #expect(bench.coordinator.activeFlow == .naming)
        #expect(presses.adding == .init(mayBegin: false, fullListReason: nil))
        await bench.quit()
    }

    @Test("The twentieth account fills the list while it is still being added")
    func theTwentieth() async throws {
        let bench = try await Self.holding(19)
        let signIn = ScriptedSignIn.granting("new", waits: true)
        bench.add("Twentieth", signIn)
        #expect(Self.presses(bench).adding == .init(mayBegin: false, fullListReason: Self.full))
        bench.escape()
        #expect(Self.presses(bench).adding == .init(mayBegin: true, fullListReason: nil))
        signIn.letGo()
        await bench.settled()
        await bench.quit()
    }

    /// The Health list's button is never dimmed, so the form opens there on a full list, and Continue says why.
    @Test("A full list dims the add with its reason. The press opens the form all the same, and Continue refuses")
    func addOnAFullList() async throws {
        let bench = try await Self.holding(20)
        let presses = Self.presses(bench)
        #expect(presses.adding == .init(mayBegin: false, fullListReason: Self.full))
        presses.add()
        #expect(bench.coordinator.activeFlow == .naming)
        #expect(bench.coordinator.submitAdd(name: "One more", provider: .anthropic).map(addFlowRefusalReason) == Self.full)
        #expect(bench.coordinator.activeFlow == .naming && bench.catalog.accounts.count == 20)
        await bench.quit()
    }

    @Test("A list that cannot be read dims the add and gives no reason, and Continue says it")
    func addOnAnUnreadableList() async throws {
        let bench = try await Self.three()
        try await Self.put(.anUnreadableList, before: bench)
        let presses = Self.presses(bench)
        #expect(presses.adding == .init(mayBegin: false, fullListReason: nil))
        presses.add()
        #expect(bench.coordinator.submitAdd(name: "One more", provider: .anthropic).map(addFlowRefusalReason)
            == "QotaFolio cannot read your account list right now. This account was not added.")
        await bench.quit()
    }
}
