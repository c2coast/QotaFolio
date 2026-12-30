import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// What a sign-in leaves when it is cut short: by Escape, by a quit, by the account list or by the Keychain. Each test
/// presses what a person presses and holds what he finds afterwards, worked out by hand from three sentences. The Keychain
/// holds the sign-ins of the accounts in the list and no other. An account that asks for a sign-in has none that works. A
/// grant that the app does not keep is ended at the provider only when the provider has said whose it is and it cannot be an
/// account's of the list, and any other is dropped, because nobody knows whether the end of one grant ends the account's
/// others. What comes once the vault has begun to write is `SavedSignInTests`.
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
        // "Finishing sign-in…", which offers Cancel.
        #expect(bench.coordinator.activeFlow == .exchanging)
        bench.escape()
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        #expect(bench.kept == bench.named)

        let next = try await bench.relaunched()
        #expect(next.catalog.recoveryAdvisory == nil)
        #expect(await next.ended() == [])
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
        #expect(await bench.ended() == [])
        let accounts = try await bench.onDisk().accounts
        #expect(bench.kept == SignInBench.items(of: accounts))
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
        #expect(bench.kept == SignInBench.items(of: accounts))
        #expect(await bench.ended() == [])
    }

    @Test("Escape as the provider hands over a grant drops it, and asks the provider to end nothing")
    func escapeAsTheGrantArrives() async throws {
        let bench = try await SignInBench()
        let signIn = ScriptedSignIn.granting("new", waits: true)
        bench.add("Work", signIn)
        try await bench.until("the sign-in was finishing") { bench.coordinator.activeFlow == .exchanging }
        bench.escape()
        signIn.letGo()
        await bench.settled()
        #expect(bench.kept == [] && bench.named == [])
        #expect(await bench.ended() == [])
        await bench.quit()
    }

    /// The quit cancels the attempt, and the grant is on its way all the same.
    @Test("A quit as the provider hands over a grant drops it, and asks the provider to end nothing")
    func quitAsTheGrantArrives() async throws {
        let bench = try await SignInBench()
        let signIn = ScriptedSignIn.granting("new", waits: true)
        bench.add("Work", signIn)
        try await bench.until("the sign-in was finishing") { bench.coordinator.activeFlow == .exchanging }
        let quit = Task { await bench.quit() }
        try await bench.until("the quit began") { bench.coordinator.beginReauth(Self.work) == .accountChangesAreClosed }
        signIn.letGo()
        try await bench.until("the grant arrived") { signIn.granted != nil }
        await quit.value
        #expect(bench.kept == [])
        #expect(await bench.ended() == [])
    }

    /// The provider's answer has come, and the vault has not begun to write.
    @Test("A new account's sign-in cancelled after the provider said whose it is, an account not in the list, is ended there",
          arguments: [true, false])
    func cancelledOnceItIsKnown(isQuit: Bool) async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.home, .connected, Self.otherIdentity)], signIns: [Self.homeSignIn])
        bench.add("Work", .granting("new"))
        try await bench.asked()
        let stop = await bench.stopTheVault()
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        #expect(bench.coordinator.activeFlow == .exchanging)
        if isQuit {
            let quit = Task { await bench.quit() }
            try await bench.until("the quit began") { bench.coordinator.beginReauth(Self.home) == .accountChangesAreClosed }
            stop.letGo()
            await quit.value
        } else {
            bench.escape()
            stop.letGo()
            await bench.settled()
        }
        #expect(bench.catalog.accounts.map(\.name) == ["Home"] && bench.kept == bench.named)
        #expect(await bench.ended() == ["refresh-new"])
        if !isQuit { await bench.quit() }
    }

    /// Uninstall deletes every sign-in, and Settings' other tabs stay live while it does.
    @Test("A sign-in under way while every sign-in is deleted is not kept, and its step leaves the screen with nothing to dismiss")
    func everySignInIsDeleted() async throws {
        let bench = try await SignInBench()
        bench.add("Work", .granting("new"))
        try await bench.asked()
        _ = await bench.vault.endEveryGrant()
        bench.provider.answer(Self.workIdentity)
        await bench.settled()
        #expect(bench.coordinator.activeFlow == nil)
        #expect(bench.kept == [] && bench.named == [] && bench.catalog.pendingReservationCount == 0)
        #expect(await bench.ended() == ["refresh-new"])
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
        try holdsTheSignIn(of: bench, before: before)

        let next = try await bench.relaunched()
        try holdsTheSignIn(of: next, before: before)
        #expect(await next.ended() == [])
        await next.quit()
    }

    private func holdsTheSignIn(of bench: SignInBench, before: String?) throws {
        let (saved, status) = try (bench.saved(Self.work), bench.account(Self.work).status)
        #expect(saved == before || status == .connected, "The account is \(status), and \(saved ?? "nothing") is saved under its name.")
    }

    /// How far a sign-in had come when he pressed Escape.
    enum Moment: CaseIterable { case finishing, asking, known }

    /// The new grant is the account's own, or nobody has said yet whose it is. To end it might end the one that works.
    @Test("Escape from a reconnect of an account that works asks the provider to end nothing, and the account's sign-in works on",
          arguments: Moment.allCases)
    func escapeFromTheReconnectOfAnAccountThatWorks(moment: Moment) async throws {
        let bench = try await SignInBench(holding: [Self.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        let signIn = ScriptedSignIn.granting("new", waits: moment == .finishing)
        bench.reconnect(Self.work, signIn)
        if moment == .finishing {
            try await bench.until("the sign-in was finishing") { bench.coordinator.activeFlow == .exchanging }
            bench.escape()
            signIn.letGo()
        } else {
            try await bench.asked()
            let stop = await bench.stopTheVault()
            if moment == .known {
                bench.provider.answer(Self.workIdentity)
                await bench.settled()
            }
            bench.escape()
            stop.letGo()
        }
        await bench.settled()
        #expect(signIn.granted == "refresh-new")
        #expect(await bench.ended() == [])
        #expect(try bench.saved(Self.work) == "claude-access-1")
        try await holdsTheCard(of: bench)
        await bench.quit()
    }

    /// The browser gave the sign-in of another account, which is not in the list.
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
            try await holdsTheCard(of: bench)
        }

        let next = try await bench.relaunched()
        next.coordinator.askIdentitiesInDoubt()
        try await holdsTheCard(of: next)
        #expect(await next.ended() == [])
        await next.quit()
    }

    private func holdsTheCard(of bench: SignInBench) async throws {
        let row = try bench.account(Self.work)
        let readWith = try #require(await bench.readWith(Self.work), "a Refresh asks the provider for the account")
        #expect(readWith == "claude-access-1")
        #expect(row.identity == Self.workIdentity && !row.identityInDoubt)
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
        bench.provider.answer(Self.workIdentity, question: 1)
        await bench.settled()
        #expect(try bench.account(Self.work).status == .connected)
        #expect(bench.kept == bench.named)
        #expect(await bench.ended() == [])
        await bench.quit()
    }

    /// The first is cancelled while its sign-in finishes, and hears of it only when the second has asked the provider, or it
    /// is cancelled while the provider is asked whose it is.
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
        let second = try await bench.asked(about: "access-second")
        first.letGo()
        await bench.settled()
        bench.provider.answer(Self.workIdentity, question: second)
        try await bench.until("the second ended") { bench.coordinator.activeFlow != .storing && bench.coordinator.activeFlow != .exchanging }
        await bench.settled()
        #expect(bench.coordinator.activeFlow == nil)
        #expect(try bench.saved(Self.work) == "access-second")
        #expect(await bench.ended() == [])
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
        #expect(left.readings == ReconnectTests.held)
        #expect(left.accounts.first?.identity == Self.workIdentity)
    }

    // MARK: - A device code

    /// The old code's attempt has not heard that it was replaced, and brings a grant after the new code is on screen.
    @Test("A new device code is on screen at once, and a sign-in that the old code still brings is not kept")
    func aNewCode() async throws {
        func code(_ code: String) -> AccountFlowPhase {
            .awaitingDeviceCode(userCode: code, verificationURL: URL(string: "https://auth.openai.com/codex/device")!, expiresAt: Polls.moment + 900)
        }
        let bench = try await SignInBench()
        let (old, new) = (ScriptedSignIn.granting("old", from: .openai, phases: [code("OLD")], waits: true),
                          ScriptedSignIn.granting("new", from: .openai, phases: [code("NEW")], waits: true))
        bench.add("Work", old)
        try await bench.until("the old code was on screen") { bench.coordinator.activeFlow == code("OLD") }
        bench.mac.signIns.append(new)
        bench.coordinator.requestNewDeviceCode()
        try await bench.until("the new code was on screen") { bench.coordinator.activeFlow == code("NEW") }
        old.letGo()
        await bench.settled()
        #expect(bench.coordinator.activeFlow == code("NEW") && bench.kept == [] && bench.provider.asked == 0)

        new.letGo()
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        let account = try #require(bench.catalog.accounts.only, "the list holds one account")
        #expect(try bench.saved(account.id) == "access-new")
        await bench.quit()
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
        #expect(await bench.ended() == [])
    }

    @Test("A sign-in that the provider refuses with a wait leaves nothing, and Try again begins once the wait is over")
    func aRefusalWithAWait() async throws {
        let bench = try await SignInBench()
        let refusal = DeviceCodeStartFailure.rateLimited(retryAt: bench.clock.now + .seconds(30))
        bench.add("Work", .failing(.startFailed(refusal)))
        try await bench.until("the sign-in failed") { bench.coordinator.activeFlow == .failed(.signIn(.startFailed(refusal))) }
        #expect(bench.kept == [] && bench.named == [])

        bench.clock.advance(by: .seconds(29))
        bench.retry(.granting("new"))
        #expect(bench.coordinator.activeFlow == .failed(.signIn(.startFailed(refusal))))
        bench.clock.advance(by: .seconds(1))
        bench.coordinator.retryActiveFlow()
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the add ended") { bench.coordinator.activeFlow == nil }
        #expect(bench.catalog.accounts.map(\.name) == ["Work"] && bench.kept == bench.named)
        await bench.quit()
    }
}
