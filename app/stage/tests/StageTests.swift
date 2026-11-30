import Foundation
import Kit
import QotaFolioCore
import Testing

/// The stage on a store in a temporary folder: what it seeds, what a later launch keeps, what it
/// refuses, and what each card of a recording says at the recording's moment.
struct StageTests {
    /// The Mac's clock when the lane first runs, an hour after the recording's moment.
    static let macNow = Script.moment.addingTimeInterval(3_600)

    @Test func `the first launch seeds the store and starts the clock at the moment, and a later one keeps both`() async throws {
        let store = try Stores.new()
        defer { Stores.remove(store) }
        let heard = Heard()
        let first = try await Stage.open(recording: Recordings.folder("two-accounts"), store: store, macNow: Self.macNow, say: heard.say)
        #expect(first.seeded)
        #expect(first.clock.clock.time(ofMac: Self.macNow) == Script.moment)
        #expect(heard.lines.first == "QF_STAGE recording=two-accounts moment=2026-11-26T14:05:00-05:00 zone=America/New_York store=seeded")
        let work = StageAccount.id(recording: "two-accounts", account: "work")
        #expect(heard.lines.contains("QF_ACCOUNT work \(work.rawValue.uuidString)"))

        let recorder = try Recorder(readingOnly: store)
        guard case .held(let accounts) = try await recorder.accounts() else { Issue.record("the store holds no accounts"); return }
        #expect(accounts.map(\.name) == ["work", "home"])
        #expect(accounts.map(\.id) == [Kit.AccountID(work), Kit.AccountID(StageAccount.id(recording: "two-accounts", account: "home"))])
        #expect(try await recorder.readings().map(\.count) == [291, 251])
        try recorder.close()

        let later = try await Stage.open(recording: Recordings.folder("two-accounts"), store: store, macNow: Self.macNow.addingTimeInterval(600), say: { _ in })
        #expect(!later.seeded)
        #expect(later.clock == first.clock)
    }

    @Test func `a store another recording seeded, or no stage seeded, is refused`() async throws {
        let store = try Stores.new()
        defer { Stores.remove(store) }
        try StageClock(recording: "another", moment: Script.moment, zone: "UTC", started: Self.macNow).write(StageClock.file(besideStore: store))
        let other = try await #require(throws: Stage.Refused.self) {
            try await Stage.open(recording: Recordings.folder("two-accounts"), store: store, macNow: Self.macNow, say: { _ in })
        }
        #expect(other.description.contains("the recording another, not two-accounts"))

        try FileManager.default.removeItem(at: StageClock.file(besideStore: store))
        try Data("not a store".utf8).write(to: store)
        let unseeded = try await #require(throws: Stage.Refused.self) {
            try await Stage.open(recording: Recordings.folder("two-accounts"), store: store, macNow: Self.macNow, say: { _ in })
        }
        #expect(unseeded.description.contains("a store no stage seeded"))
    }

    @Test func `the sign-ins are in the item store in memory, each as the vault reads it`() async throws {
        let store = try Stores.new()
        defer { Stores.remove(store) }
        let stage = try await Stage.open(recording: Recordings.folder("two-accounts"), store: store, macNow: Self.macNow, say: { _ in })
        let work = StageAccount.id(recording: "two-accounts", account: "work")
        let item = try #require(try stage.itemStore.read(CredentialReference(accountID: work)))
        let envelope = try StoredTokenCoder.decode(item)
        #expect(envelope.revision == StageAccount.revision(recording: "two-accounts", account: "work"))
        guard case .anthropic(let access, let refresh, let expires) = envelope.payload else { Issue.record("not an Anthropic sign-in"); return }
        #expect([access, refresh].map(Self.text) == ["work.access", "work.refresh"])
        #expect(expires == Script.moment.addingTimeInterval(28_500))
        #expect(try stage.itemStore.enumerateReferences().count == 2)
    }

    @Test @MainActor func `each card of two-accounts says what says.txt says, once the real asking is answered at the moment`() async throws {
        let folder = Recordings.folder("two-accounts")
        let store = try Stores.new()
        defer { Stores.remove(store) }
        let stage = try await Stage.open(recording: folder, store: store, macNow: Self.macNow, say: { _ in })
        let recording = stage.recording
        let ids = recording.accounts.map { StageAccount.id(recording: recording.name, account: $0.name) }
        let accounts = zip(ids, recording.accounts).enumerated().map { place, account in
            AccountConfig(id: account.0, name: account.1.name, provider: account.1.provider, credentialReference: CredentialReference(accountID: account.0),
                          displayOrder: place, authorizationState: .connected)
        }

        // The Collector as the app runs it on the stage: the player as the network, the recording's sign-ins
        // in the item store in memory, and a clock standing at the recording's moment.
        let (engine, desk) = try await Polls.engine(on: stage.player, clock: StandingClock(at: recording.moment),
                                                    itemStore: stage.itemStore, accounts: accounts, store: store)
        for id in ids {
            await engine.poll(id, trigger: .accountAdded, manualCycle: nil)
        }
        let recorder = try await desk.kept()
        defer { try? recorder.close() }

        let words = TimeWords(timeZone: recording.zone, now: recording.moment)
        let cards = try Says.read(folder.appending(path: "says.txt"))
        #expect(cards.map(\.label) == ["work, Anthropic", "home, Anthropic"])
        for card in cards {
            let name = String(card.label.prefix { $0 != "," })
            let id = Kit.AccountID(StageAccount.id(recording: recording.name, account: name))
            // The seeded history is the recording's; the newest asking is the one the Collector just made.
            let newest = try #require(try await recorder.askings(of: id).last)
            guard case .reading(let sent) = newest.outcome, newest.trigger == .accountAdded, sent.at == recording.moment else {
                Issue.record("\(card.label): the newest asking is not the poll at the moment"); continue
            }
            let readings = try await recorder.recentReadings(of: id).map(\.reading)
            let now = try #require(AccountNow(readings: readings, asked: newest, words: words))
            #expect(now.rows.map(\.spoken) == card.rows, "\(card.label)")
        }
    }

    static func text(_ secret: SecretString) -> String {
        var text = ""
        secret.withUnsafeRawValue { text = $0 }
        return text
    }
}

/// `says.txt`: each card's spoken label, unindented, then its rows, indented. `#` starts a comment.
enum Says {
    struct Card: Equatable {
        let label: String
        var rows: [String]
    }

    static func read(_ file: URL) throws -> [Card] {
        try String(contentsOf: file, encoding: .utf8).split(separator: "\n").reduce(into: []) { cards, line in
            guard !line.hasPrefix("#"), !line.allSatisfy(\.isWhitespace) else { return }
            if line.hasPrefix(" ") {
                cards[cards.count - 1].rows.append(line.trimmingCharacters(in: .whitespaces))
            } else {
                cards.append(Card(label: String(line), rows: []))
            }
        }
    }
}

/// A store's path in a folder of its own.
enum Stores {
    static func new() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "stage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "history.sqlite")
    }

    static func remove(_ store: URL) {
        try? FileManager.default.removeItem(at: store.deletingLastPathComponent())
    }
}
