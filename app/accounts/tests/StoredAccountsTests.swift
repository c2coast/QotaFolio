import Foundation
import Kit
@testable import QotaFolioKit
@testable import Store
import Testing

/// The store's answer about the accounts, as the app's load state, on stores in a temporary folder.
/// The expected states come from the rule the sweep of the Keychain rests on: it deletes only when
/// the accounts are loaded, so a store that never held one is missing, and a store that cannot say
/// which there are is unreadable, never loaded and never missing.
@MainActor
@Suite("The accounts on the store")
struct StoredAccountsTests {
    static let work = "00000000-0000-4000-8000-00000000000A"
    static let home = "00000000-0000-4000-8000-00000000000B"
    static let studio = "00000000-0000-4000-8000-00000000000D"
    static let revision = "00000000-0000-4000-8000-0000000000C0"

    static func kept(_ id: String, _ name: String, order: Int, status: Kit.Account.Status = .connected) -> Kit.Account {
        Kit.Account(id: AccountID(id), provider: .anthropic, name: name, order: order, status: status, identity: nil)
    }

    /// The load state and the accounts of a catalog that read this store.
    static func loaded(_ recorder: Recorder?) async -> (CatalogLoadState, [Account]) {
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        return (catalog.loadState, catalog.accounts)
    }

    @Test("A store that never held an account is missing, and one whose accounts were all removed is loaded and empty")
    func missingAndEmptied() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        #expect(await Self.loaded(recorder) == (.missing, []))
        try await recorder.setAccounts([])
        #expect(await Self.loaded(recorder) == (.loaded, []))
    }

    @Test("A store's accounts load whole, each with its id, its sign-in named from the id, its place and its status")
    func loadedWhole() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([
            Self.kept(Self.home, "Home", order: 7, status: .needsSignIn(failedRevision: Self.revision)),
            Self.kept(Self.work, "Work", order: 3),
        ])
        let (state, accounts) = await Self.loaded(recorder)
        #expect(state == .loaded)
        #expect(accounts.map(\.id.rawValue) == [Self.work, Self.home])
        #expect(accounts.map { CredentialReference(accountID: $0.id)?.rawValue }
            == ["account/00000000-0000-4000-8000-00000000000A", "account/00000000-0000-4000-8000-00000000000B"])
        #expect(accounts.map(\.name) == ["Work", "Home"])
        #expect(accounts.map(\.order) == [0, 1])
        #expect(accounts.map(\.status) == [
            .connected, .needsSignIn(failedRevision: Self.revision),
        ])
    }

    @Test("A migration from 1.0.0 that failed leaves the accounts unreadable, never loaded and never missing")
    func failedMigration() async throws {
        let folder = try LegacyFolder()
        try folder.write("catalog.json", Data("not a catalog".utf8))
        let recorder = try Recorder(file: folder.store)
        await #expect(throws: (any Error).self) { try await recorder.migrate(from: [folder.folder], at: .distantPast) }
        #expect(await Self.loaded(recorder) == (.unreadable, []))
    }

    @Test("A migration from 1.0.0 that began and never ended leaves the accounts unreadable, never loaded and never missing")
    func unfinishedMigration() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        // What a run leaves when the app stops inside it: the row it wrote before it began, with no outcome.
        try await recorder.db.write { try $0.execute(sql: "INSERT INTO migration (at, folders) VALUES (0, '[]')") }
        #expect(try await recorder.migrations().map(\.outcome) == [.unfinished])
        #expect(await Self.loaded(recorder) == (.unreadable, []))
    }

    @Test("A store that did not open, or that holds an id not written as the app writes one, is unreadable")
    func noStoreAndAForeignID() async throws {
        #expect(await Self.loaded(nil) == (.unreadable, []))
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([Self.kept(Self.work, "Work", order: 0), Self.kept(Self.home.lowercased(), "Home", order: 1)])
        #expect(await Self.loaded(recorder) == (.unreadable, []))
    }

    @Test("A store whose refused revision is not written as the app writes one is unreadable")
    func aForeignRevision() async throws {
        for revision in ["not-a-revision", Self.revision.lowercased()] {
            let recorder = try Recorder(file: try LegacyFolder().store)
            try await recorder.setAccounts([
                Self.kept(Self.work, "Work", order: 0), Self.kept(Self.home, "Home", order: 1, status: .needsSignIn(failedRevision: revision)),
            ])
            #expect(await Self.loaded(recorder) == (.unreadable, []), "\(revision)")
        }
    }

    /// What a later build's store holds after the person goes back to this one: an account of a provider
    /// whose folder this build does not have. A provider's id has no hyphen, so no folder of any build
    /// names this one. Leaving that account out would leave its sign-in named by no account, and the
    /// sweep would delete it; so the list is unreadable and the sweep only counts.
    @Test("A store that holds an account of a provider no folder names is unreadable, never loaded without it")
    func aProviderThisBuildDoesNotKnow() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([Self.kept(Self.work, "Work", order: 0), Self.kept(Self.home, "Home", order: 1)])
        let foreign = "UPDATE account SET provider = 'a-later-provider' WHERE id = '\(Self.home)'"
        try await recorder.db.write { try $0.execute(sql: foreign) }
        #expect(await Self.loaded(recorder) == (.unreadable, []))
    }

    @Test("An account read back and written again keeps its id and its refused revision, letter for letter")
    func idsKeepTheirCase() async throws {
        let account = Self.kept(Self.home, "Home", order: 0, status: .needsSignIn(failedRevision: Self.revision))
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([account])
        let catalog = AccountCatalog(recorder: recorder)
        await catalog.load()
        let id = try #require(catalog.accounts.first).id
        #expect(CredentialReference(accountID: id)?.rawValue == "account/00000000-0000-4000-8000-00000000000B")
        // The list is written whole at each change, so the second name's write is the account as it was.
        for name in ["Studio", "Home"] {
            catalog.rename(id, to: name)
            await catalog.drainPendingCommits()
        }
        #expect(try await recorder.accounts() == .held([account]))
    }

    @Test("A hidden id kept in lower case hides the store's account kept in upper case, and the others keep their order")
    func hiddenMeetAsUUIDs() async throws {
        let folder = try LegacyFolder()
        let recorder = try Recorder(file: folder.store)
        try await recorder.setAccounts([
            Self.kept(Self.work, "Work", order: 2), Self.kept(Self.home, "Home", order: 1), Self.kept(Self.studio, "Studio", order: 0),
        ])
        let kept = try await StoredUsage(readingOnly: folder.store, workSince: nil)
        let hidden = HiddenAccounts.ids(stored: [Self.home.lowercased()])
        #expect(kept.visible(hiding: hidden).map(\.name) == ["Studio", "Work"])
        #expect(kept.hidden(hidden).map(\.name) == ["Home"])
    }

    /// The board reads JSON, and prices with everybody's rates where there is no store.
    @Test("The board is given the person's agents and the accounts he sees, and nothing where there is no store")
    func boardRecord() async throws {
        let folder = try LegacyFolder(), now = Date(timeIntervalSince1970: 1_764_763_200)
        let words = TimeWords(timeZone: try #require(TimeZone(identifier: "UTC")), now: now), hidden: Set = [AccountID(Self.home)]
        #expect(await StoredBoard(readingOnly: folder.store, hiding: hidden, sessionWeek: nil, words: words) == nil)
        let recorder = try Recorder(file: folder.store)
        try await recorder.setAccounts([Self.kept(Self.work, "Work", order: 0), Self.kept(Self.home, "Home", order: 1)])
        try await recorder.add(Spent(at: now, week: nil, dollars: [:], finished: [], runs: [Run(
            turn: "t1", agent: "a1", conversation: "c1", parent: "c1", kind: .subagent, type: nil, workflow: nil, background: nil, opened: .launch, whole: true,
            model: "claude-opus-5-6", effort: "high", startedAt: now - 60, endedAt: now, outcome: .answer, requests: 2, first: 1_000, last: 3_000,
            tokens: Run.Tokens(input: 1, written5m: 2, written1h: 0, read: 4, output: 5), steps: 1, firstRead: 500, lastOutput: 3,
            answerChars: 9, parentAtStart: nil, parentAtEnd: nil, briefChars: 10)]))
        let board = try #require(await StoredBoard(readingOnly: folder.store, hiding: hidden, sessionWeek: nil, words: words))
        struct Given: Decodable {
            struct Agent: Decodable { let model: String, steps: Int }
            struct Week: Decodable { let of: String, opus: Double? }
            let agents: [Agent], week: [Week], halfUntil: String?
        }
        let given = try JSONDecoder().decode(Given.self, from: Data(try #require(board.record).utf8))
        #expect(given.agents.map(\.model) == ["opus-5-6"] && given.agents.map(\.steps) == [1])
        #expect(given.week.map(\.of) == ["Work"] && given.week.first?.opus == nil && given.halfUntil == nil)
        #expect(board.takes(["2", "opus", "high"])?.contains("2 Opus agents at high") == true)
        #expect(board.takes(["2", "opus", "enormous"]) == nil)
    }

    /// Two accounts at one place can only come from the store, which reads them in the order of their ids' text.
    @Test("Two accounts the store holds at one place load in the order of their ids")
    func equalInOrder() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([
            Self.kept(Self.studio, "Studio", order: 1), Self.kept(Self.home, "Home", order: 1), Self.kept(Self.work, "Work", order: 1),
        ])
        #expect(await Self.loaded(recorder).1.map(\.name) == ["Work", "Home", "Studio"])
    }

    /// `qfv id` prints an account's id in lower case, and the verify skill's recipes press the buttons by it.
    @Test("Each button of an account is found by the account's id in lower case")
    func identifiersInLowerCase() async throws {
        let recorder = try Recorder(file: try LegacyFolder().store)
        try await recorder.setAccounts([Self.kept(Self.home, "Home", order: 0)])
        let home = try #require(await Self.loaded(recorder).1.first).id
        #expect(AXIdentifiers.accountSummary(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.summary")
        #expect(AXIdentifiers.accountMoreActions(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.moreActions")
        #expect(AXIdentifiers.accountReauthenticate(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.reauthenticate")
        #expect(AXIdentifiers.accountReconnectRefusal(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.reconnectRefusal")
        #expect(AXIdentifiers.accountRetry(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.retry")
        #expect(AXIdentifiers.accountOpenSettings(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.openSettings")
        #expect(AXIdentifiers.accountMoveUp(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.moveUp")
        #expect(AXIdentifiers.accountMoveDown(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.moveDown")
        #expect(SettingsAXIdentifiers.accountActions(home) == "qotafolio.settings.account.00000000-0000-4000-8000-00000000000b.actions")
        #expect(SettingsAXIdentifiers.accountRefusal(home) == "qotafolio.settings.account.00000000-0000-4000-8000-00000000000b.refusal")
        #expect(AXIdentifiers.accountMoveToTop(home) == "qotafolio.account.00000000-0000-4000-8000-00000000000b.moveToTop")
    }
}
