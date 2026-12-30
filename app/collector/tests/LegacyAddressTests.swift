import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
@testable import Store
import Testing

/// The email addresses in the `catalog.json` that version 1.0.0 left on a Mac, and in the one a build before it left, and
/// an opening of this version as the launch does it: the addresses go, and nothing else of the earlier files changes. The
/// catalogs are written by hand, letter for letter as 1.0.0's encoder wrote them, before the opening and after it.
@Suite("The catalogs of earlier versions keep no email address")
struct LegacyAddressTests {
    /// Two Claude accounts with an address, one with an organization and one that needs a new sign-in, a ChatGPT account,
    /// which never had one, and a Claude account 1.0.0 had not asked the provider about.
    static let held = #"{"accounts":[{"credentialReference":"account\/00000000-0000-4000-8000-00000000000A","displayOrder":0,"id":{"rawValue":"00000000-0000-4000-8000-00000000000A"},"name":"Work","provider":"anthropic","providerIdentity":{"accountKey":"acct-1","emailAddress":"work@example.com","organizationKey":"org-1"},"status":"connected"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000B","displayOrder":1,"failedRevision":{"rawValue":"00000000-0000-4000-8000-0000000000C0"},"id":{"rawValue":"00000000-0000-4000-8000-00000000000B"},"name":"Café \/ 家 \"2\"","provider":"anthropic","providerIdentity":{"accountKey":"acct-2","emailAddress":"home@example.com"},"status":"needsReauthentication"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000C","displayOrder":2,"id":{"rawValue":"00000000-0000-4000-8000-00000000000C"},"name":"ChatGPT","provider":"openai","providerIdentity":{"accountKey":"acct-3"},"status":"connected"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000D","displayOrder":3,"id":{"rawValue":"00000000-0000-4000-8000-00000000000D"},"name":"New","provider":"anthropic","status":"connected"}],"schemaVersion":1}"#

    static let forgotten = #"{"accounts":[{"credentialReference":"account\/00000000-0000-4000-8000-00000000000A","displayOrder":0,"id":{"rawValue":"00000000-0000-4000-8000-00000000000A"},"name":"Work","provider":"anthropic","providerIdentity":{"accountKey":"acct-1","organizationKey":"org-1"},"status":"connected"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000B","displayOrder":1,"failedRevision":{"rawValue":"00000000-0000-4000-8000-0000000000C0"},"id":{"rawValue":"00000000-0000-4000-8000-00000000000B"},"name":"Café \/ 家 \"2\"","provider":"anthropic","providerIdentity":{"accountKey":"acct-2"},"status":"needsReauthentication"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000C","displayOrder":2,"id":{"rawValue":"00000000-0000-4000-8000-00000000000C"},"name":"ChatGPT","provider":"openai","providerIdentity":{"accountKey":"acct-3"},"status":"connected"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000D","displayOrder":3,"id":{"rawValue":"00000000-0000-4000-8000-00000000000D"},"name":"New","provider":"anthropic","status":"connected"}],"schemaVersion":1}"#

    /// The catalog a build before 1.0.0 left in the sandbox container, with an account the App Group's does not hold.
    static let older = #"{"accounts":[{"credentialReference":"account\/00000000-0000-4000-8000-00000000000E","displayOrder":0,"id":{"rawValue":"00000000-0000-4000-8000-00000000000E"},"name":"Old","provider":"anthropic","providerIdentity":{"accountKey":"acct-5","emailAddress":"old@example.com","organizationKey":"org-5"},"status":"connected"}],"schemaVersion":1}"#

    static let olderForgotten = #"{"accounts":[{"credentialReference":"account\/00000000-0000-4000-8000-00000000000E","displayOrder":0,"id":{"rawValue":"00000000-0000-4000-8000-00000000000E"},"name":"Old","provider":"anthropic","providerIdentity":{"accountKey":"acct-5","organizationKey":"org-5"},"status":"connected"}],"schemaVersion":1}"#

    static let accounts = [
        Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000A"), provider: .anthropic, name: "Work", order: 0, status: .connected,
                    identity: .init(accountKey: "acct-1", organizationKey: "org-1")),
        Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000B"), provider: .anthropic, name: "Café / 家 \"2\"", order: 1,
                    status: .needsSignIn(failedRevision: "00000000-0000-4000-8000-0000000000C0"),
                    identity: .init(accountKey: "acct-2", organizationKey: nil)),
        Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000C"), provider: .openai, name: "ChatGPT", order: 2, status: .connected,
                    identity: .init(accountKey: "acct-3", organizationKey: nil)),
        Kit.Account(id: AccountID("00000000-0000-4000-8000-00000000000D"), provider: .anthropic, name: "New", order: 3, status: .connected,
                    identity: nil),
    ]

    /// The catalog in a folder of 1.0.0's files, its owner's alone to read, as 1.0.0 left it.
    static func write(_ catalog: String, into folder: LegacyFolder) throws {
        try folder.write("catalog.json", Data(catalog.utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file(folder).path)
    }

    static func file(_ folder: LegacyFolder) -> URL { folder.folder.appending(path: "catalog.json") }

    static func catalog(_ folder: LegacyFolder) throws -> String { String(decoding: try Data(contentsOf: file(folder)), as: UTF8.self) }

    /// Which file is at the catalog's path and when it was last written. Any write changes one or the other.
    static func written(_ folder: LegacyFolder) throws -> [String] {
        let found = try FileManager.default.attributesOfItem(atPath: file(folder).path)
        return ["\(found[.systemFileNumber]!)", "\((found[.modificationDate] as! Date).timeIntervalSince1970)"]
    }

    /// One launch's opening, closed again: what the store says of the accounts, or nil when there is no store.
    static func open(_ folder: LegacyFolder, as legacy: LegacyFiles? = nil) async throws -> Recorder.Accounts? {
        let none = folder.root.appending(path: "no-container", directoryHint: .isDirectory)
        let opened = await UsageRecord.opened(store: folder.store, legacy: legacy ?? .left(folder.folder, earlier: none), now: { Upgrade.start },
                                              log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "history"))
        let accounts = try await opened?.recorder.accounts()
        try opened?.recorder.close()
        return accounts
    }

    @Test("The first opening carries the accounts and takes the addresses out of the catalog, letter for letter what it was otherwise, and the books stay as they were")
    func theFirstOpening() async throws {
        let folder = try LegacyFolder()
        try Self.write(Self.held, into: folder)
        try folder.write("usage-history.json", Data(LegacyBooksTests.trace.utf8))
        try folder.write("usage-snapshots.json", Data(LegacyBooksTests.snapshots.utf8))
        #expect(try LegacyCatalog.accounts(Data(Self.held.utf8)) == Self.accounts)

        #expect(try await Self.open(folder) == .held(Self.accounts))

        #expect(try Self.catalog(folder) == Self.forgotten)
        #expect(try LegacyCatalog.accounts(Data(contentsOf: Self.file(folder))) == Self.accounts)
        #expect(try FileManager.default.attributesOfItem(atPath: Self.file(folder).path)[.posixPermissions] as? Int == 0o600)
        #expect(try Data(contentsOf: folder.folder.appending(path: "usage-history.json")) == Data(LegacyBooksTests.trace.utf8))
        #expect(try Data(contentsOf: folder.folder.appending(path: "usage-snapshots.json")) == Data(LegacyBooksTests.snapshots.utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.folder.path).sorted()
            == ["catalog.json", "usage-history.json", "usage-snapshots.json"])

        // A migration of the changed files into a new store carries the same.
        let again = try Recorder(file: folder.root.appending(path: "again.sqlite"))
        let carried = try await again.migrate(from: [folder.folder], at: Upgrade.start)
        #expect(carried.accounts == Self.accounts)
        #expect(carried.readings == [.init(account: Upgrade.work, added: 4, present: 0)])
        try again.close()
    }

    @Test("Version 1.0.0 put back reads every account of the changed catalog, each with its identity and no address")
    func readByTheFirstVersion() async throws {
        let folder = try LegacyFolder()
        try Self.write(Self.held, into: folder)
        _ = try await Self.open(folder)

        let read = try FirstVersion.accounts(at: Self.file(folder))
        #expect(read.map(\.name) == ["Work", "Café / 家 \"2\"", "ChatGPT", "New"])
        #expect(read.map(\.providerIdentity) == [
            .init(accountKey: "acct-1", organizationKey: "org-1", emailAddress: nil),
            .init(accountKey: "acct-2", organizationKey: nil, emailAddress: nil),
            .init(accountKey: "acct-3", organizationKey: nil, emailAddress: nil), nil,
        ])
        #expect(read.map(\.status) == [.connected, .needsReauthentication, .connected, .connected])
    }

    /// What is at the catalog's path and is not a catalog with an address in it.
    enum Other: String, CaseIterable, CustomTestStringConvertible {
        case notJSON, brokenRule, overTheLimit, noAddress, unreadable, link

        var testDescription: String { rawValue }

        var catalog: String {
            switch self {
            case .notJSON: #"not a catalog of work@example.com"#
            // The sign-in of the first account is named from no account's id.
            case .brokenRule: held.replacing(#"account\/00000000-0000-4000-8000-00000000000A"#, with: "account")
            // 1.0.0 read 131,072 bytes at most.
            case .overTheLimit: held + String(repeating: " ", count: 131_072)
            case .noAddress: forgotten
            case .unreadable, .link: held
            }
        }
    }

    @Test("What is not a catalog, breaks a rule, is over its limit, cannot be read or is a link is left alone, and so is a catalog with no address",
          arguments: Other.allCases)
    func leftAlone(_ other: Other) async throws {
        let folder = try LegacyFolder()
        // The migration has finished, on a Mac with no files of 1.0.0's, so each later opening has a store.
        #expect(try await Self.open(folder) == .neverHeld)
        try Self.write(other.catalog, into: folder)
        let file = Self.file(folder), target = folder.root.appending(path: "elsewhere.json")
        switch other {
        case .unreadable:
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        case .link:
            try FileManager.default.moveItem(at: file, to: target)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)
        default: break
        }
        let before = try Self.written(folder)

        #expect(try await Self.open(folder) == .neverHeld)

        #expect(try Self.written(folder) == before)
        if other == .unreadable { try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }
        #expect(try Self.catalog(folder) == other.catalog)
    }

    @Test("A second opening writes nothing, and an address that 1.0.0 put back wrote since is gone after the next")
    func laterOpenings() async throws {
        let folder = try LegacyFolder()
        try Self.write(Self.held, into: folder)
        _ = try await Self.open(folder)
        let first = try Self.written(folder)
        #expect(try await Self.open(folder) == .held(Self.accounts))
        #expect(try Self.written(folder) == first)

        try Self.write(Self.held, into: folder)
        #expect(try await Self.open(folder) == .held(Self.accounts))
        #expect(try Self.catalog(folder) == Self.forgotten)
    }

    @Test("In a folder that cannot be written the catalog stays whole and the store opens, and the next opening takes the addresses out")
    func aFolderThatCannotBeWritten() async throws {
        let folder = try LegacyFolder()
        try Self.write(Self.held, into: folder)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.folder.path) }
        #expect(try await Self.open(folder) == .held(Self.accounts))
        #expect(try Self.catalog(folder) == Self.held)

        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.folder.path)
        #expect(try await Self.open(folder) == .held(Self.accounts))
        #expect(try Self.catalog(folder) == Self.forgotten)
    }

    @Test("The catalog of a build before 1.0.0 loses its address at the same opening, gives the store no account, and a second opening writes neither file")
    func theOlderCatalog() async throws {
        let group = try LegacyFolder(), container = try LegacyFolder()
        try Self.write(Self.held, into: group)
        try Self.write(Self.older, into: container)
        let both = LegacyFiles.left(group.folder, earlier: container.folder)

        #expect(try await Self.open(group, as: both) == .held(Self.accounts))

        #expect(try Self.catalog(group) == Self.forgotten)
        #expect(try Self.catalog(container) == Self.olderForgotten)
        let first = try [Self.written(group), Self.written(container)]
        #expect(try await Self.open(group, as: both) == .held(Self.accounts))
        #expect(try [Self.written(group), Self.written(container)] == first)
    }

    @Test("A folder that cannot be written does not keep the address in the other", arguments: [true, false])
    func oneFolderFails(groupFails: Bool) async throws {
        let group = try LegacyFolder(), container = try LegacyFolder()
        try Self.write(Self.held, into: group)
        try Self.write(Self.older, into: container)
        let locked = groupFails ? group.folder : container.folder
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }

        #expect(try await Self.open(group, as: .left(group.folder, earlier: container.folder)) == .held(Self.accounts))

        #expect(try Self.catalog(group) == (groupFails ? Self.held : Self.forgotten))
        #expect(try Self.catalog(container) == (groupFails ? Self.olderForgotten : Self.older))
    }

    @Test("A recording's folder is only read: its catalog keeps the address it was written with")
    func aRecording() async throws {
        let folder = try LegacyFolder()
        try Self.write(Self.held, into: folder)
        let before = try Self.written(folder)
        #expect(try await Self.open(folder, as: .recorded(folder.folder)) == .held(Self.accounts))
        #expect(try Self.catalog(folder) == Self.held)
        #expect(try Self.written(folder) == before)
    }
}

/// How version 1.0.0 read its catalog, from its own source at the tag `v1.0.0`: `trustedCatalogFile` of CatalogFileIO.swift
/// for the file, `AccountCatalogCodec.decode` for the rules, `AccountRecord.init(from:)` for a row, and
/// `ProviderAccountIdentity`, whose decoder the compiler wrote, for an identity.
private enum FirstVersion {
    struct Corrupt: Error {}

    struct Wrapped: Decodable, Hashable { let rawValue: UUID }

    struct Identity: Decodable, Equatable { let accountKey: String, organizationKey: String?, emailAddress: String? }

    struct Envelope: Decodable { let schemaVersion: UInt16, accounts: [Record] }

    struct Record: Decodable {
        enum Provider: String, Decodable { case anthropic, openai }
        enum Status: String, Decodable { case connected, needsReauthentication }
        enum Key: String, CodingKey { case id, name, provider, credentialReference, displayOrder, status, failedRevision, providerIdentity }

        let id: Wrapped, name: String, provider: Provider, credentialReference: String, displayOrder: Int, status: Status
        let failedRevision: Wrapped?, providerIdentity: Identity?

        init(from decoder: any Decoder) throws {
            let values = try decoder.container(keyedBy: Key.self)
            id = try values.decode(Wrapped.self, forKey: .id)
            name = try values.decode(String.self, forKey: .name)
            provider = try values.decode(Provider.self, forKey: .provider)
            credentialReference = try values.decode(String.self, forKey: .credentialReference)
            displayOrder = try values.decode(Int.self, forKey: .displayOrder)
            status = try values.decode(Status.self, forKey: .status)
            failedRevision = try values.decodeIfPresent(Wrapped.self, forKey: .failedRevision)
            providerIdentity = try? values.decodeIfPresent(Identity.self, forKey: .providerIdentity)
            guard status == .needsReauthentication || failedRevision == nil else { throw Corrupt() }
        }
    }

    static func accounts(at file: URL) throws -> [Record] {
        let found = try FileManager.default.attributesOfItem(atPath: file.path)
        guard found[.type] as? FileAttributeType == .typeRegular, found[.referenceCount] as? Int == 1,
              let mode = found[.posixPermissions] as? Int, mode & 0o7022 == 0,
              let size = found[.size] as? Int, size <= 128 * 1024 else { throw Corrupt() }
        let envelope = try JSONDecoder().decode(Envelope.self, from: Data(contentsOf: file))
        guard envelope.schemaVersion == 1, envelope.accounts.count <= 5, Set(envelope.accounts.map(\.id)).count == envelope.accounts.count,
              envelope.accounts.allSatisfy({ $0.credentialReference == "account/\($0.id.rawValue.uuidString)" }) else { throw Corrupt() }
        return envelope.accounts
    }
}
