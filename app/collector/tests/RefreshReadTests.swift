import Foundation
import QotaFolioCore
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
        desk.store.reconcile(accounts: [Polls.config(Polls.claude), Polls.config(Polls.codex)],
                             reauthenticated: [Polls.claude: CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000B2")!)])
        desk.store.requestRefreshAll()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        #expect(try await desk.answered().count == 2)
    }

    @Test(.timeLimit(.minutes(1)))
    func `an account whose sign-in ended is not among the read, though its last asking read it`() async throws {
        let desk = try await Self.bothRead()
        var claude = Polls.config(Polls.claude)
        claude.authorizationState = .needsReauthentication(failedRevision: Polls.revision)
        desk.store.reconcile(accounts: [claude, Polls.config(Polls.codex)], reauthenticated: [:])
        desk.store.requestRefreshAll()
        #expect(desk.store.manualRefresh == .completed(id: 1, read: [Polls.codex]))
        #expect(try await desk.answered().count == 2)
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

    /// Two accounts read once by a store that runs.
    static func bothRead() async throws -> Desk {
        let desk = try await Polls.desk(Servers([.anthropicUsage: [.init(200, Answers.claude)], .openAIUsage: [.init(200, Answers.codex)]]))
        desk.store.start()
        await desk.settled()
        return desk
    }
}
