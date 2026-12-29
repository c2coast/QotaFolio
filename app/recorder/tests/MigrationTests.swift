import Foundation
import Kit
import QotaFolioModel
@testable import Store
import Testing

/// The one migration from version 1.0.0, on files its own encoders wrote. Each expected value is worked
/// by hand from the polls in `Upgrade`.
@Suite("The migration from 1.0.0")
struct MigrationTests {
    let at = Date(timeIntervalSince1970: 1_764_100_000)
    let work = Kit.AccountID("00000000-0000-4000-8000-00000000000A")

    @Test("An upgrade keeps each account whole, with the same id, and every reading the files hold")
    func anUpgrade() async throws {
        let folder = try LegacyFolder()
        try Upgrade.write(into: folder)
        let recorder = try Recorder(file: folder.store)
        let carried = try await recorder.migrate(from: [folder.folder], at: at)

        let accounts = [
            Account(id: work, provider: .anthropic, name: "Work", order: 0, status: .connected,
                    identity: .init(accountKey: "acct-1", organizationKey: "org-1", emailAddress: "person@example.com")),
            Account(id: Kit.AccountID("00000000-0000-4000-8000-00000000000B"), provider: .openai, name: "Home", order: 1,
                    status: .needsSignIn(failedRevision: "00000000-0000-4000-8000-0000000000C0"), identity: nil),
        ]
        #expect(carried.accounts == accounts)
        #expect(try await recorder.accounts() == .held(accounts))

        // Three polls twenty minutes apart: the trace kept each, and the snapshot is the third, whole.
        #expect(carried.readings == [.init(account: work, added: 4, present: 0)])
        let readings = try #require(try await recorder.readings().first)
        #expect(readings.map(\.at) == [0, 1200, 2400].map { Upgrade.start + $0 })
        let session = Limit.Kind(model: nil, period: .session)
        // The trace's readings: its amounts in hundredths, and the week's reset rebuilt to the minute.
        #expect(Set(readings[1].limits) == [
            SentReading.Limit(kind: session, used: 12, resets: Upgrade.start + 4 * 3600),
            SentReading.Limit(kind: .week, used: 41.5, resets: Upgrade.start + 3 * 86400),
        ])
        // The snapshot's: each as sent, the second of the reset and the severity kept, and the rest of the card.
        #expect(readings[2] == SentReading(
            account: work, at: Upgrade.start + 2400,
            limits: [SentReading.Limit(kind: session, used: 14, resets: Upgrade.start + 4 * 3600),
                     SentReading.Limit(kind: .week, used: 43, resets: Upgrade.start + 3 * 86400 + 1, severity: .warning)],
            plan: "Max 5x", extraUsage: .init(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: 25, currency: "USD"),
            credits: .init(count: 7, dollars: 0.7)))
        #expect(try await recorder.recentReadings().map(\.last) == [readings[2]])
        #expect(try await recorder.migrations().map(\.outcome) == [.carried])
    }

    @Test("A fresh install has no files, carries nothing, and leaves a store that never held an account")
    func aFreshInstall() async throws {
        let folder = try LegacyFolder()
        let recorder = try Recorder(file: folder.store)
        let carried = try await recorder.migrate(from: [folder.folder], at: at)
        #expect(carried == Recorder.Carried(accounts: [], readings: [], unread: []))
        #expect(try await recorder.accounts() == .neverHeld)
        #expect(try await recorder.readings().isEmpty)
        #expect(try await recorder.migrations() == [
            .init(at: at, folders: [folder.folder.path], outcome: .carried, accounts: 0, readingsAdded: 0, readingsPresent: 0, unread: []),
        ])
    }

    @Test("A second run adds nothing and changes nothing, and is kept as a run")
    func runTwice() async throws {
        let folder = try LegacyFolder()
        try Upgrade.write(into: folder)
        let recorder = try Recorder(file: folder.store)
        _ = try await recorder.migrate(from: [folder.folder], at: at)
        let (accounts, readings, census) = (try await recorder.accounts(), try await recorder.readings(), try await recorder.census())

        let again = try await recorder.migrate(from: [folder.folder, folder.folder], at: at + 60)
        #expect(again == Recorder.Carried(accounts: [], readings: [.init(account: work, added: 0, present: 8)], unread: []))
        #expect(try await recorder.accounts() == accounts)
        #expect(try await recorder.readings() == readings)
        #expect(try await recorder.census().readings == census.readings)
        #expect(try await recorder.migrations().map(\.readingsAdded) == [4, 0])
    }

    @Test("A book of history that does not read is left out and named, and the accounts are carried")
    func aBrokenBook() async throws {
        let folder = try LegacyFolder()
        try Upgrade.write(into: folder)
        try folder.write("usage-history.json", Data("not a book".utf8))
        let recorder = try Recorder(file: folder.store)
        let carried = try await recorder.migrate(from: [folder.folder], at: at)

        #expect(carried.accounts.map(\.name) == ["Work", "Home"])
        guard case .held(let held) = try await recorder.accounts() else {
            Issue.record("a store whose history did not read holds no accounts: \(try await recorder.accounts())")
            return
        }
        #expect(held == carried.accounts)
        // The trace is gone. The snapshots' book still reads, and it holds the third poll alone.
        #expect(carried.readings == [.init(account: work, added: 1, present: 0)])
        #expect(carried.unread.count == 1)
        #expect(carried.unread.first?.contains("usage-history.json") == true)
        let runs = try await recorder.migrations()
        #expect(runs.map(\.outcome) == [.carried])
        #expect(runs.map(\.unread) == [carried.unread])
    }

    @Test("A folder of 1.0.0's files that the app may not read fails the migration, and is never taken for no files")
    func aFolderThatCannotBeRead() async throws {
        let folder = try LegacyFolder()
        try Upgrade.write(into: folder)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.folder.path) }
        let recorder = try Recorder(file: folder.store)

        await #expect(throws: (any Error).self) { try await recorder.migrate(from: [folder.folder], at: at) }
        guard case .migrationUnsettled = try await recorder.accounts() else {
            Issue.record("a store whose 1.0.0 folder could not be read says \(try await recorder.accounts())")
            return
        }
        #expect(try await recorder.readings().isEmpty)
    }

    @Test("A catalog that breaks a rule of 1.0.0 fails the whole migration, and the store is as it was",
          arguments: [Breach.sixAccounts, .signInOfAnotherAccount, .failedRevisionWhileConnected])
    func aBrokenCatalog(_ breach: Breach) async throws {
        let first = try LegacyFolder()
        try first.writeBooks((0..<3).map { (Upgrade.work, Upgrade.poll($0)) })
        let recorder = try Recorder(file: first.store)
        _ = try await recorder.migrate(from: [first.folder], at: at)
        let readings = try await recorder.readings()

        let broken = try LegacyFolder()
        try broken.writeBooks([(Upgrade.home, Upgrade.poll(5))])
        try breach.write(into: broken)
        await #expect(throws: (any Error).self) { try await recorder.migrate(from: [broken.folder], at: at + 60) }

        #expect(try await recorder.readings() == readings)
        guard case .migrationUnsettled = try await recorder.accounts() else {
            Issue.record("a store whose migration failed reads as \(try await recorder.accounts())")
            return
        }
        guard case .failed = try await recorder.migrations().last?.outcome else {
            Issue.record("the failed run is not kept as failed")
            return
        }
    }

    enum Breach: CustomTestStringConvertible {
        case sixAccounts, signInOfAnotherAccount, failedRevisionWhileConnected

        var testDescription: String { "\(self)" }

        func write(into folder: LegacyFolder) throws {
            switch self {
            case .sixAccounts:
                try folder.writeCatalog((0..<6).map { k in
                    let id = QotaFolioModel.AccountID(rawValue: UUID())
                    return AccountConfig(id: id, name: "A\(k)", provider: .anthropic, credentialReference: CredentialReference(accountID: id),
                                         displayOrder: k, authorizationState: .connected)
                })
            case .signInOfAnotherAccount:
                try folder.writeCatalog([AccountConfig(id: Upgrade.home, name: "Home", provider: .openai,
                                                       credentialReference: CredentialReference(accountID: Upgrade.work), displayOrder: 0,
                                                       authorizationState: .connected)])
            case .failedRevisionWhileConnected:
                // 1.0.0's encoder cannot write it, so the file is written as a hand would.
                let id = "00000000-0000-4000-8000-00000000000B", revision = "00000000-0000-4000-8000-0000000000C0"
                try folder.write("catalog.json", Data("""
                    {"schemaVersion":1,"accounts":[{"id":{"rawValue":"\(id)"},"name":"Home","provider":"openai",
                    "credentialReference":"account/\(id)","displayOrder":0,"status":"connected","failedRevision":{"rawValue":"\(revision)"}}]}
                    """.utf8))
            }
        }
    }
}
