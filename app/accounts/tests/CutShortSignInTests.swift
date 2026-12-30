import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a sign-in leaves when it is cut short: by Escape, by a quit, by the account list or by the Keychain. Each test
/// presses what a person presses and holds what he finds afterwards, worked out by hand from three sentences. The Keychain
/// holds the sign-ins of the accounts in the list and no other. An account that asks for a sign-in has none that works. A
/// grant that the app does not keep is ended at the provider.
///
/// Each `withKnownIssue` is a fault that the app has today, in the words of what a person meets. It turns the test red on
/// the day the fault is gone, and is then taken off. The cause of most is one order: the coordinator saves a sign-in first
/// and asks the provider whose it is second, for up to ten seconds, and nothing holds the attempt once it is cancelled.
@MainActor
@Suite("What a sign-in cut short leaves")
struct CutShortSignInTests {
    static let (work, home) = (SignInBench.work, SignInBench.home)
    nonisolated static let (workIdentity, otherIdentity) = (ReconnectRuleTests.work, ReconnectRuleTests.other)
    /// Work's sign-in before the test: `claude-access-1`, under `Polls.revision`.
    static let workSignIn = Polls.signIns[0]
    static let homeSignIn = SeededSignIn(
        account: home, revision: Bench.second, receivedAt: Polls.moment - 3_600, provider: .anthropic,
        access: "access-home", refresh: "refresh-home", expiresAt: Polls.moment + 25_200, providerAccount: nil)

    static func account(_ id: AccountID, _ status: Account.Status = .connected, _ identity: Account.ProviderIdentity,
                        order: Int = 0, inDoubt: Bool = false) -> Account {
        Account(id: id, provider: .anthropic, name: id == work ? "Work" : "Home", order: order, status: status, identity: identity,
                identityInDoubt: inDoubt)
    }

    // MARK: - An add

    @Test("Escape while the provider is asked whose a new account's sign-in is leaves no sign-in that no account names",
          arguments: [true, false])
    func escapeFromAnAdd(isFirstAccount: Bool) async throws {
        let bench = try await isFirstAccount
            ? SignInBench()
            : SignInBench(holding: [Self.account(Self.home, .connected, Self.otherIdentity)], signIns: [Self.homeSignIn])
        bench.add("Work", .granting("new"))
        try await bench.asked()
        bench.escape()
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        withKnownIssue("An add that is cancelled while the provider is asked whose it is stays in the Keychain, and no account names it.") {
            #expect(bench.kept == bench.named)
        }

        let next = try await bench.relaunched()
        withKnownIssue("After a first add that was cancelled, the next launch says that an account list is missing, and none was ever lost.") {
            #expect(next.catalog.recoveryAdvisory == nil)
        } when: { isFirstAccount }
        let lost = try await next.lost()
        withKnownIssue("After a later add that was cancelled, the next launch deletes the sign-in, and its grant stays good at the provider.") {
            #expect(lost == [])
        } when: { !isFirstAccount }
        await next.quit()
    }

    @Test("A quit while the provider is asked whose a new account's sign-in is leaves no sign-in that no account names",
          arguments: [true, false])
    func quitDuringAnAdd(isAnswered: Bool) async throws {
        let bench = try await SignInBench()
        bench.add("Work", .granting("new"))
        try await bench.asked()
        let quit = Task { await bench.quit() }
        if isAnswered {
            try await bench.until("the quit began") { bench.coordinator.beginReauth(Self.work) == .accountChangesAreClosed }
            bench.provider.answer(Self.workIdentity)
        }
        await quit.value
        let accounts = try await bench.onDisk().accounts
        withKnownIssue("A quit does not wait for a sign-in that is saved and not yet in the list, so it stays with no account.") {
            #expect(bench.kept == SignInBench.items(of: accounts))
        }
    }

    @Test("An account list that fails while a new account's sign-in is being saved leaves no sign-in that no account names")
    func theListFails() async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.home, .connected, Self.otherIdentity)], signIns: [Self.homeSignIn])
        bench.add("Work", .granting("new"))
        try await bench.asked()
        try bench.recorder.close()
        bench.catalog.rename(Self.home, to: "Elsewhere")
        await bench.catalog.drainPendingCommits()
        #expect(bench.catalog.loadState == .unreadable)
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        withKnownIssue("An add that the account list could not take stays in the Keychain, and no account names it.") {
            #expect(bench.kept == bench.named)
        }
        await bench.quit()
    }

    @Test("A second sign-in to an account already here is gone after the quit, when the Keychain first refused to delete it")
    func theKeychainRefusesTheDelete() async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        bench.add("Again", .granting("again"))
        try await bench.asked()
        bench.mac.items.refuse([.delete])
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add was refused") { bench.coordinator.activeFlow == .failed(.alreadyConnected(accountName: "Work")) }
        bench.mac.items.refuse([])
        await bench.quit()
        let accounts = try await bench.onDisk().accounts
        withKnownIssue("A duplicate that the Keychain would not delete is not tried again at the quit, and stays with no account.") {
            #expect(bench.kept == SignInBench.items(of: accounts))
        }
    }

    @Test("Escape as the provider hands over a grant leaves no grant good that nothing on the Mac can end")
    func escapeAsTheGrantArrives() async throws {
        let bench = try await SignInBench()
        let signIn = ScriptedSignIn.granting("new", waits: true)
        bench.add("Work", signIn)
        try await bench.until("the sign-in was finishing") { bench.coordinator.activeFlow == .exchanging }
        bench.escape()
        signIn.letGo()
        await bench.settled()
        #expect(bench.kept == [] && bench.named == [])
        let lost = try await bench.lost()
        withKnownIssue("A grant that arrives as the sign-in is cancelled is dropped, and stays good at the provider.") {
            #expect(lost == [])
        }
        await bench.quit()
    }

    // MARK: - A reconnect

    /// Work asks for a sign-in: its own was refused, or its item is gone from the Keychain, and then the list knows no
    /// sign-in that failed.
    @Test("Escape from a reconnect does not leave an account asking for a sign-in while one that works is saved under its name",
          arguments: [true, false])
    func escapeFromTheReconnectOfARefusedAccount(isRefusalKnown: Bool) async throws {
        let failed = isRefusalKnown ? Polls.revision.rawValue.uuidString : nil
        let bench = try await SignInBench(holding: [Self.account(Self.work, .needsSignIn(failedRevision: failed), Self.workIdentity)],
                                          signIns: isRefusalKnown ? [Self.workSignIn] : [])
        let before = try bench.saved(Self.work)
        bench.reconnect(Self.work, .granting("new"))
        try await bench.asked()
        bench.escape()
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        try holdsTheSignIn(
            of: bench, before: before,
            "A reconnect that is cancelled while the provider is asked is saved, and the account goes on asking for a sign-in.")

        let next = try await bench.relaunched()
        try holdsTheSignIn(
            of: next, before: before,
            "No launch takes up the sign-in that a cancelled reconnect saved, for an account whose own was gone from the Keychain.",
            when: !isRefusalKnown)
        await next.quit()
    }

    private func holdsTheSignIn(of bench: SignInBench, before: String?, _ fault: Comment, when isFaulty: Bool = true) throws {
        let (saved, status) = try (bench.saved(Self.work), bench.account(Self.work).status)
        withKnownIssue(fault) {
            #expect(saved == before || status == .connected, "The account is \(status), and \(saved ?? "nothing") is saved under its name.")
        } when: { isFaulty }
    }

    /// The browser gave the sign-in of another account, which is not in the list. The card may be read with it only when
    /// the list says whose it is, or that it is in doubt.
    @Test("A reconnect cut short does not leave an account's card read with another account's sign-in under the old name",
          arguments: [true, false])
    func cutShortReconnectToAnotherAccount(isQuit: Bool) async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        bench.reconnect(Self.work, .granting("other"))
        try await bench.asked()
        if !isQuit {
            bench.escape()
            bench.provider.answer(Self.otherIdentity)
            await bench.settled()
            try await holdsTheCard(of: bench, "A cancelled reconnect to another account feeds the old account's card, with no doubt recorded.")
        }

        let next = try await bench.relaunched()
        next.coordinator.askIdentitiesInDoubt()
        try await holdsTheCard(of: next, "After a launch too: nothing asks whose the saved sign-in is, so the card is another account's until he signs in again.")
        await next.quit()
    }

    private func holdsTheCard(of bench: SignInBench, _ fault: Comment) async throws {
        let row = try bench.account(Self.work)
        let readWith = try #require(await bench.readWith(Self.work), "a Refresh asks the provider for the account")
        withKnownIssue(fault) {
            #expect(readWith == "claude-access-1" || row.identity == Self.otherIdentity || row.identityInDoubt,
                    "The card is read with \(readWith), under the identity \(row.identity?.accountKey ?? "none"), in doubt: \(row.identityInDoubt).")
        }
    }

    @Test("The late answer of a cancelled reconnect leaves the sign-in of the reconnect after it")
    func twoReconnects() async throws {
        let bench = try await SignInBench(
            holding: [Self.account(Self.work, .connected, Self.workIdentity), Self.account(Self.home, .connected, Self.otherIdentity, order: 1)],
            signIns: [Self.workSignIn, Self.homeSignIn])
        bench.reconnect(Self.work, .granting("home-again"))
        try await bench.asked()
        bench.escape()
        bench.reconnect(Self.work, .granting("work-again"))
        await bench.settled()
        bench.provider.answer(Self.otherIdentity, question: 0)
        await bench.settled()
        // The second reconnect may wait for the first to end before it asks, and today it does not.
        if bench.provider.asked > 1 { bench.provider.answer(Self.workIdentity, question: 1) }
        await bench.settled()
        #expect(try bench.account(Self.work).status == .connected)
        withKnownIssue("The first reconnect's answer, a duplicate, deletes what the second saved, and the account says it is connected.") {
            #expect(bench.kept == bench.named)
        }
        await bench.quit()
    }

    /// The first is cancelled while its sign-in finishes, or while the provider is asked whose it is. The second case works
    /// today, because the vault is done with the first by then.
    @Test("A reconnect pressed at once after a cancelled one goes through", arguments: [true, false])
    func reconnectPressedAgain(isFinishing: Bool) async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        let first = ScriptedSignIn.granting("first", waits: isFinishing)
        bench.reconnect(Self.work, first)
        try await bench.until("the sign-in got as far as the case says") {
            isFinishing ? bench.coordinator.activeFlow == .exchanging : bench.provider.asked == 1
        }
        bench.escape()
        bench.reconnect(Self.work, .granting("second"))
        await bench.settled()
        first.letGo()
        if !isFinishing { bench.provider.answer(Self.workIdentity) }
        await bench.settled()
        withKnownIssue("A reconnect pressed before the cancelled one has ended fails, and says that the sign-in could not be saved.") {
            #expect(bench.coordinator.activeFlow != .failed(.storeFailed))
        } when: { isFinishing }
        await bench.quit()
    }

    /// Work's sign-in is in doubt, and is in truth another account's. The launch asks whose it is. Before the answer comes
    /// he signs Work in again, as itself.
    @Test("A late answer about the sign-in before a reconnect leaves the account its history and its name at the provider")
    func aLateAnswer() async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.work, .connected, Self.workIdentity, inDoubt: true)],
                                          signIns: [Self.workSignIn], readings: ReconnectTests.held)
        bench.coordinator.askIdentitiesInDoubt()
        try await bench.asked()
        bench.reconnect(Self.work, .granting("work-again"))
        try await bench.asked(2)
        bench.provider.answer(Self.workIdentity, question: 1)
        await bench.settled()
        #expect(try bench.account(Self.work).identityInDoubt == false)
        bench.provider.answer(Self.otherIdentity, question: 0)
        await bench.settled()
        await bench.quit()
        let left = try await bench.onDisk()
        withKnownIssue("The late answer forgets the account's history.") {
            #expect(left.readings == ReconnectTests.held)
        }
        withKnownIssue("The late answer gives the account another's identity.") {
            #expect(left.accounts.first?.identity == Self.workIdentity)
        }
    }

    // MARK: - Not cut short

    /// The answer the provider gave, or none within the wait.
    @Test("A new account whose provider says whose it is, cannot say, or does not answer in time is in the list with its sign-in",
          arguments: [.some(workIdentity), .some(nil), nil] as [Account.ProviderIdentity??])
    func anAdd(answer: Account.ProviderIdentity??) async throws {
        let bench = try await SignInBench(patience: answer == nil ? .milliseconds(20) : .seconds(600))
        bench.add("Work", .granting("new"))
        try await bench.asked()
        if let answer { bench.provider.answer(answer) }
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        await bench.quit()
        let accounts = try await bench.onDisk().accounts
        #expect(accounts.map(\.name) == ["Work"] && accounts.map(\.identity) == [answer ?? nil])
        #expect(bench.kept == SignInBench.items(of: accounts))
        #expect(try bench.saved(#require(accounts.first?.id)) == "access-new")
        #expect(try await bench.lost() == [])
    }

    @Test("A sign-in that the provider refuses with a wait leaves nothing, and Try again begins once the wait is over")
    func aRefusalWithAWait() async throws {
        let bench = try await SignInBench()
        let refusal = DeviceCodeStartFailure.rateLimited(retryAt: bench.clock.now + .seconds(30))
        bench.add("Work", .failing(.startFailed(refusal)))
        try await bench.until("the sign-in failed") { bench.coordinator.activeFlow == .failed(.startFailed(refusal)) }
        #expect(bench.kept == [] && bench.named == [])

        bench.clock.advance(by: .seconds(29))
        bench.retry(.granting("new"))
        #expect(bench.coordinator.activeFlow == .failed(.startFailed(refusal)))
        bench.clock.advance(by: .seconds(1))
        bench.coordinator.retryActiveFlow()
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        #expect(bench.catalog.accounts.map(\.name) == ["Work"] && bench.kept == bench.named)
        await bench.quit()
    }
}
