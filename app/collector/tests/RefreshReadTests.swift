import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// What a Refresh says it read once it is over: the accounts that are signed in and whose last asking brought a
/// reading, as the loops hold them at that moment. The panel's sentence counts the accounts it shows that are not
/// among them. Each server answers in two seconds of the test's clock.
@Suite("What a Refresh read")
@MainActor
struct RefreshReadTests {
    /// The start reads the account at 2 s, and the store holds that reading. The Refresh at 202 s fails. When it is
    /// over the store still says the asking of the start, because the failure is handed to it and not yet written.
    @Test(.timeLimit(.minutes(1)))
    func `an account that was read before and fails in this Refresh is not among the read`() async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude), .init(500, "")]])
        let desk = try await Polls.desk(servers, accounts: [Polls.claude])
        desk.store.start()
        await desk.settled()
        try await MarkTests.until { desk.store.askings[Polls.claude]?.at == Polls.moment }
        servers.clock.advance(by: .seconds(200))
        desk.store.requestRefreshAll()
        await desk.settled()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: []))
        #expect(try await desk.answered().map(\.asking.outcome)
            == [.reading(AskingTests.claudeReading(at: Polls.moment + 2)), .noReading(.unavailable)])
    }

    /// Both accounts are read at the start, and Claude is then signed in again. A Refresh seconds later asks neither,
    /// because each was asked less than 180 seconds ago. Codex still has its reading, and Claude waits for the first
    /// one of its new sign-in.
    @Test(.timeLimit(.minutes(1)))
    func `an account signed in again is not among the read until its first reading`() async throws {
        let desk = try await Self.bothRead()
        desk.store.reconcile(accounts: [Polls.config(Polls.claude), Polls.config(Polls.codex)], reauthenticated: [Polls.claude: Self.second])
        desk.store.requestRefreshAll()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        #expect(try await desk.answered().count == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func `an account whose sign-in ended is not among the read, though its last asking read it`() async throws {
        let desk = try await Self.bothRead()
        desk.store.reconcile(accounts: [Self.ended(Polls.claude), Polls.config(Polls.codex)], reauthenticated: [:])
        desk.store.requestRefreshAll()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        #expect(try await desk.answered().count == 2)
    }

    /// The Refresh waits for Claude alone, whose server never answers it, so nothing else can end it.
    @Test(.timeLimit(.minutes(1)))
    func `a Refresh is over when the only account still asked is removed`() async throws {
        let desk = try await Self.waitingForClaude()
        desk.store.reconcile(accounts: [Polls.config(Polls.codex)], reauthenticated: [:])
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        _ = try await desk.answered()
    }

    @Test(.timeLimit(.minutes(1)))
    func `a Refresh is over when the sign-in of the only account still asked ends`() async throws {
        let desk = try await Self.waitingForClaude()
        desk.store.reconcile(accounts: [Self.ended(Polls.claude), Polls.config(Polls.codex)], reauthenticated: [:])
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        _ = try await desk.answered()
    }

    /// The Refresh asked Claude a moment ago, so its new sign-in is not asked for 180 seconds and its part of the
    /// Refresh ends at once. The Refresh read Codex, whose sign-in ended since, so it ends with neither read.
    @Test(.timeLimit(.minutes(1)))
    func `a Refresh that a new sign-in ends counts no account whose sign-in ended in the same reconcile`() async throws {
        let desk = try await Self.waitingForClaude()
        desk.store.reconcile(accounts: [Polls.config(Polls.claude), Self.ended(Polls.codex)], reauthenticated: [Polls.claude: Self.second])
        #expect(desk.store.manualRefresh == .completed(id: 1, read: []))
        _ = try await desk.answered()
    }

    /// Claude's sign-in ended before the store knew it, or while it did. The catalog then says connected with no new
    /// sign-in reported, and a Refresh finds nothing it may ask. The new sign-in has it asked.
    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func `an account connected again is not asked until its new sign-in is reported`(known: Bool) async throws {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude)]])
        let desk = try await Polls.desk(servers, accounts: known ? [Polls.claude] : [])
        desk.store.start()
        await desk.settled()
        let asked = known ? 1 : 0
        desk.store.reconcile(accounts: [Self.ended(Polls.claude)], reauthenticated: [:])
        desk.store.reconcile(accounts: [Polls.config(Polls.claude)], reauthenticated: [:])
        servers.clock.advance(by: .seconds(200))
        desk.store.requestRefreshAll()
        await desk.settled()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: []))
        #expect(servers.sent.count == asked)
        desk.store.reconcile(accounts: [Polls.config(Polls.claude)], reauthenticated: [Polls.claude: Self.second])
        await desk.settled()
        #expect(servers.sent.count == asked + 1)
        _ = try await desk.answered()
    }

    /// The menu's Refresh asks this as it opens.
    @Test func `there is an account from the moment it is added until it is removed, whether or not it can be asked`() async throws {
        let desk = try await Polls.desk(Servers([:]), accounts: [])
        #expect(!desk.store.hasAccount)
        var claude = Polls.config(Polls.claude)
        claude.authorizationState = .needsReauthentication(failedRevision: nil)
        desk.store.reconcile(accounts: [claude], reauthenticated: [:])
        #expect(desk.store.hasAccount)
        desk.store.reconcile(accounts: [], reauthenticated: [:])
        #expect(!desk.store.hasAccount)
        #expect(try await desk.answered().isEmpty)
    }

    /// The sign-in that replaces the first.
    static let second = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!)

    /// The account once its first sign-in has ended.
    static func ended(_ id: QotaFolioModel.AccountID) -> AccountConfig {
        var account = Polls.config(id)
        account.authorizationState = .needsReauthentication(failedRevision: Polls.revision)
        return account
    }

    /// Two accounts read at the start, then a Refresh 200 seconds later that has read Codex and waits for Claude.
    static func waitingForClaude() async throws -> Desk {
        let servers = Servers([.anthropicUsage: [.init(200, Answers.claude), .hold], .openAIUsage: [.init(200, Answers.codex)]])
        let desk = try await Polls.desk(servers)
        desk.store.start()
        await desk.settled()
        servers.clock.advance(by: .seconds(200))
        desk.store.requestRefreshAll()
        await desk.store.loops[Polls.codex]?.asking?.task.value
        #expect(desk.store.manualRefresh == .inProgress(id: 1))
        return desk
    }

    /// Two accounts read once by a store that runs.
    static func bothRead() async throws -> Desk {
        let desk = try await Polls.desk(Servers([.anthropicUsage: [.init(200, Answers.claude)], .openAIUsage: [.init(200, Answers.codex)]]))
        desk.store.start()
        await desk.settled()
        return desk
    }
}
