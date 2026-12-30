import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// A sign-in from the moment the vault writes it to the moment its row is in the list. The write and the row belong together,
/// so each test holds that both are there at the end, or neither, whatever comes between them. The bench keeps the item in
/// the Keychain and holds the answer, as a slow Keychain does.
@MainActor
@Suite("Once a sign-in is being saved")
struct SavedSignInTests {
    static let work = SignInBench.work
    nonisolated static let (workIdentity, otherIdentity) = (ReconnectRuleTests.work, ReconnectRuleTests.other)
    static let workSignIn = CutShortSignInTests.workSignIn

    /// The item is in the Keychain, and the row is not yet written. The step on screen, "Saving sign-in…", offers no Cancel.
    @Test("Escape once a sign-in is being saved changes nothing: it is saved, and its account has it", arguments: [true, false])
    func escapeWhileItIsSaved(isAdd: Bool) async throws {
        let bench = try await isAdd
            ? SignInBench()
            : SignInBench(holding: [CutShortSignInTests.account(Self.work, .needsSignIn(failedRevision: nil), Self.workIdentity)], signIns: [Self.workSignIn])
        bench.mac.keychain.hold()
        if isAdd { bench.add("Work", .granting("new")) } else { bench.reconnect(Self.work, .granting("new")) }
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the sign-in was in the Keychain") { bench.mac.keychain.isHolding }
        bench.escape()
        #expect(bench.coordinator.activeFlow == .storing)
        bench.mac.keychain.letGo()
        try await bench.until("the sign-in ended") { bench.coordinator.activeFlow == nil }
        let account = try #require(bench.catalog.accounts.first, "the list holds the account")
        #expect(account.name == "Work" && account.status == .connected && account.identity == Self.workIdentity)
        #expect(try bench.saved(account.id) == "access-new")
        #expect(bench.kept == bench.named)
        await bench.quit()
    }

    /// The write has begun when he quits, and the Keychain answers after that.
    @Test("A quit while a sign-in is being saved waits for it, and the account is there when the app opens again", arguments: [true, false])
    func quitWhileItIsSaved(isAdd: Bool) async throws {
        let bench = try await isAdd
            ? SignInBench()
            : SignInBench(holding: [CutShortSignInTests.account(Self.work, .needsSignIn(failedRevision: nil), Self.workIdentity)], signIns: [Self.workSignIn])
        bench.mac.keychain.hold()
        if isAdd { bench.add("Work", .granting("new")) } else { bench.reconnect(Self.work, .granting("new")) }
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the sign-in was in the Keychain") { bench.mac.keychain.isHolding }
        let opened = Task { try await bench.relaunched() }
        try await bench.until("the quit began") { bench.coordinator.beginReauth(Self.work) == .accountChangesAreClosed }
        bench.mac.keychain.letGo()

        let next = try await opened.value
        let account = try #require(next.catalog.accounts.only, "the list holds one account")
        #expect(account.name == "Work" && account.status == .connected && account.identity == Self.workIdentity && !account.identityInDoubt)
        #expect(try next.saved(account.id) == "access-new")
        #expect(next.kept == next.named && next.catalog.recoveryAdvisory == nil)
        await next.quit()
    }

    @Test("An account removed while its reconnect is being saved is gone, with both its sign-ins")
    func removedWhileItIsSaved() async throws {
        let bench = try await SignInBench(holding: [CutShortSignInTests.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        bench.mac.keychain.hold()
        bench.reconnect(Self.work, .granting("new"))
        try await bench.asked()
        bench.provider.answer(Self.workIdentity)
        try await bench.until("the sign-in was in the Keychain") { bench.mac.keychain.isHolding }
        #expect(bench.coordinator.removeAccount(Self.work) == nil)
        #expect(bench.coordinator.activeFlow == nil)
        bench.mac.keychain.letGo()
        await bench.settled()
        #expect(bench.catalog.accounts == [] && bench.kept == [])
        #expect(bench.coordinator.pendingConnectedAnnouncement == nil)
        #expect(await bench.ended() == ["refresh-new"])
        await bench.quit()
    }

    /// The add was of an account that is not in the list, and the reconnect's grant is the account's own.
    @Test("A sign-in that the locked Keychain refuses leaves the account the one it had, and only a new account's grant is ended",
          arguments: [true, false])
    func theKeychainIsLocked(isAdd: Bool) async throws {
        let bench = try await SignInBench(holding: [CutShortSignInTests.account(Self.work, .connected, Self.workIdentity)], signIns: [Self.workSignIn])
        if isAdd { bench.add("Home", .granting("new")) } else { bench.reconnect(Self.work, .granting("new")) }
        try await bench.asked()
        bench.mac.items.refuse([.write])
        bench.provider.answer(isAdd ? Self.otherIdentity : Self.workIdentity)
        try await bench.until("the sign-in failed") { bench.coordinator.activeFlow == .failed(.storageUnavailable) }
        await bench.settled()
        #expect(bench.catalog.accounts.map(\.name) == ["Work"] && bench.catalog.accounts.map(\.status) == [.connected])
        #expect(bench.kept == bench.named)
        #expect(try bench.saved(Self.work) == "claude-access-1")
        #expect(await bench.ended() == (isAdd ? ["refresh-new"] : []))
        await bench.quit()
    }

    /// The list fails before the sign-in is written, and refuses the row, or while it is written, and takes the row back out.
    /// The provider said that the sign-in is not Home's, or it could not say, and then it may be Home's and is not ended.
    @Test("An account list that fails while a new account's sign-in is being saved leaves no sign-in that no account names",
          arguments: [(true, true), (true, false), (false, true), (false, false)], [workIdentity, nil])
    func theListFails(when: (isBeforeTheWrite: Bool, deletesAtOnce: Bool), answer: Account.ProviderIdentity?) async throws {
        let (isBeforeTheWrite, deletesAtOnce) = when
        let bench = try await SignInBench(holding: [CutShortSignInTests.account(SignInBench.home, .connected, Self.otherIdentity)],
                                          signIns: [CutShortSignInTests.homeSignIn])
        bench.add("Work", .granting("new"))
        try await bench.asked()
        if isBeforeTheWrite {
            try bench.recorder.close()
            bench.catalog.rename(SignInBench.home, to: "Elsewhere")
            await bench.catalog.drainPendingCommits()
            #expect(bench.catalog.loadState == .unreadable)
        } else {
            bench.mac.keychain.hold()
        }
        if !deletesAtOnce { bench.mac.items.refuse([.delete]) }
        bench.provider.answer(answer)
        if !isBeforeTheWrite {
            try await bench.until("the sign-in was in the Keychain") { bench.mac.keychain.isHolding }
            try bench.recorder.close()
            bench.mac.keychain.letGo()
        }
        await bench.settled()
        #expect(bench.catalog.loadState == .unreadable && bench.catalog.accounts.map(\.name) == ["Home"])
        #expect(bench.coordinator.activeFlow == (isBeforeTheWrite ? .failed(.storeFailed) : nil))
        if deletesAtOnce { #expect(bench.kept == bench.named) }
        // A Keychain that would not delete it is asked once more at the quit.
        bench.mac.items.refuse([])
        await bench.quit()
        #expect(bench.kept == bench.named)
        #expect(await bench.ended() == (answer == nil ? [] : ["refresh-new"]))
    }
}
