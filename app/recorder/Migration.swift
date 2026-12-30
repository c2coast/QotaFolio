import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// What one run of the migration carried: the accounts, and each account's readings, those it
    /// added and those the store held already.
    public struct Carried: Hashable, Sendable {
        /// Empty when the store held accounts already, or when no folder holds a catalog.
        public let accounts: [Account]
        public let readings: [Readings]
        /// Each book of history that was there and did not read, with why. It was left out.
        public let unread: [String]

        public struct Readings: Hashable, Sendable {
            public let account: AccountID
            public let added: Int
            public let present: Int
        }
    }

    /// One run of the migration as the store keeps it: when it ran, from which folders, how it ended,
    /// and its counts.
    public struct Migration: Hashable, Sendable {
        public let at: Date
        public let folders: [String]
        public let outcome: Outcome
        public let accounts: Int?
        public let readingsAdded: Int?
        public let readingsPresent: Int?
        /// Each book of history that was there and did not read, with why.
        public let unread: [String]

        public enum Outcome: Hashable, Sendable {
            case carried
            case failed(String)
            /// It began and never ended: the app stopped inside it.
            case unfinished
        }
    }

    /// The one migration from version 1.0.0: every folder of its files into the store, in one
    /// transaction, or nothing. The migration only reads the originals. What the app changes in them,
    /// `forgetAddresses(in:)` does.
    ///
    /// The accounts come from the catalog of the last folder that holds one, and only into a store that
    /// never held an account. Every catalog is read as strictly as 1.0.0 read it, and one that breaks a
    /// rule fails the whole migration. A book of history that does not read is left out and named, so
    /// a broken history never keeps the accounts from being carried. The history goes in reading by
    /// reading, the trace's and the snapshots', and a reading the store holds already is not added
    /// again, so folders that overlap merge and a second run adds nothing. What 1.0.0 derived, its
    /// forecast file and its ledger of completed weeks, is not carried.
    ///
    /// Each run is kept, before it begins and again when it ends, so a migration that failed or did not
    /// finish never reads as a store with no accounts.
    public func migrate(from folders: [URL], at moment: Date) async throws -> Carried {
        let paths = folders.map(\.path)
        let list = String(decoding: try JSONEncoder().encode(paths), as: UTF8.self)
        let run = try await db.write { db in
            try db.execute(sql: "INSERT INTO migration (at, folders) VALUES (?, ?)", arguments: [moment.timeIntervalSince1970, list])
            return db.lastInsertedRowID
        }
        do {
            return try await db.write { db in
                let files = try folders.map(Self.legacyFiles)
                var accounts: [Account] = []
                if case .held = try Self.accounts(db) {} else if let catalog = files.last(where: { $0.catalog != nil })?.catalog {
                    try Self.setAccounts(catalog, db)
                    accounts = catalog
                }
                var order: [AccountID] = [], counts: [AccountID: (added: Int, present: Int)] = [:]
                for file in files {
                    for (sent, source) in file.trace.joined().map({ ($0, Source.legacyHistory) }) + file.snapshots.map({ ($0, Source.legacySnapshot) }) {
                        let added = try Self.ingest(sent, from: source, recordedAt: moment, db).added
                        if counts[sent.account] == nil { order.append(sent.account) }
                        counts[sent.account, default: (0, 0)].added += added ? 1 : 0
                        counts[sent.account, default: (0, 0)].present += added ? 0 : 1
                    }
                }
                let readings = order.map { Carried.Readings(account: $0, added: counts[$0]!.added, present: counts[$0]!.present) }
                let unread = files.flatMap(\.unread)
                try db.execute(sql: """
                    UPDATE migration SET outcome = 'carried', accounts = ?, readingsAdded = ?, readingsPresent = ?, unread = ? WHERE id = ?
                    """, arguments: [accounts.count, readings.map(\.added).reduce(0, +), readings.map(\.present).reduce(0, +),
                                     String(decoding: try JSONEncoder().encode(unread), as: UTF8.self), run])
                return Carried(accounts: accounts, readings: readings, unread: unread)
            }
        } catch {
            try? await db.write { db in
                try db.execute(sql: "UPDATE migration SET outcome = 'failed', failure = ? WHERE id = ?", arguments: [String(describing: error), run])
            }
            throw error
        }
    }

    /// Every run of the migration, oldest first.
    public func migrations() async throws -> [Migration] {
        try await db.read(Self.migrations)
    }

    // MARK: - The counts

    /// What a store holds, counted: the accounts, the readings of each account by source and by limit,
    /// the answers, the askings, the watch spans, and every run of the migration.
    public struct Census: Hashable, Sendable {
        public let accounts: Accounts
        /// For each account and source, the readings, `limit` absent, and the readings that carry each limit.
        public let readings: [Count]
        public let answers: Int
        public let askings: Int
        public let watchSpans: Int
        public let migrations: [Migration]

        public struct Count: Hashable, Sendable {
            public let account: AccountID
            public let source: Source
            public let limit: Limit.Kind?
            public let count: Int
        }
    }

    public func census() async throws -> Census {
        try await db.read { db in
            func count(_ table: String) throws -> Int { try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \(table)") ?? 0 }
            let totals = try Row.fetchAll(db, sql: """
                SELECT account, source, COUNT(*) AS n FROM reading AS r GROUP BY account, source
                ORDER BY (SELECT MIN(id) FROM reading WHERE account = r.account), MIN(id)
                """)
            let every = try Self.limits(where: "1", [], db)
            let limits = try Row.fetchAll(db, sql: """
                SELECT account, source, model, label, period, seconds, COUNT(*) AS n FROM (\(every.sql))
                GROUP BY account, source, model, label, period, seconds ORDER BY MIN(reading), model, label
                """, arguments: every.arguments)
            var counts: [Census.Count] = []
            for total in totals {
                let account: String = total["account"], source: String = total["source"]
                counts.append(.init(account: AccountID(account), source: try Self.word(Source.self, source), limit: nil, count: total["n"]))
                for row in limits where row["account"] == account && row["source"] == source {
                    counts.append(.init(account: AccountID(account), source: try Self.word(Source.self, source), limit: Self.kind(row), count: row["n"]))
                }
            }
            return Census(accounts: try Self.accounts(db), readings: counts, answers: try count("answer"), askings: try count("asking"),
                          watchSpans: try count("watch"), migrations: try Self.migrations(db))
        }
    }

    // MARK: - 1.0.0's files

    struct LegacyFiles {
        let catalog: [Account]?
        let trace: [[SentReading]]
        let snapshots: [SentReading]
        let unread: [String]
    }

    /// One folder of version 1.0.0's files, each read in full and then decoded. A file that is not
    /// there is no file, and only that: one the app may not read, or that the disk does not give,
    /// is a file that did not read. A catalog that is there and does not read fails the migration,
    /// because the accounts cannot be guessed. A book of history that does not read is left out and
    /// named.
    static func legacyFiles(_ folder: URL) throws -> LegacyFiles {
        func read<T>(_ name: String, _ decode: (Data) throws -> T) throws -> T? {
            let file = folder.appending(path: name)
            do {
                return try decode(Data(contentsOf: file))
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                return nil
            } catch {
                throw Refused(description: "\(file.path): \(error)")
            }
        }
        var unread: [String] = []
        func book<T>(_ name: String, _ decode: (Data) throws -> [T]) -> [T] {
            do {
                return try read(name, decode) ?? []
            } catch {
                unread.append(String(describing: error))
                return []
            }
        }
        let catalog = try read("catalog.json", LegacyCatalog.accounts)
        let trace = book("usage-history.json", LegacyHistory.trace)
        let snapshots = book("usage-snapshots.json", LegacyHistory.snapshots)
        return LegacyFiles(catalog: catalog, trace: trace, snapshots: snapshots, unread: unread)
    }

    /// Takes the email addresses out of the `catalog.json` that version 1.0.0, or a build before it, left in this
    /// folder, and changes nothing else there: the app keeps no address beside an account, and 1.0.0 put back still reads
    /// every account.
    ///
    /// Only the launch calls it, on the Mac's own folders and at each opening, because 1.0.0 put back writes the
    /// address of the next sign-in into its folder. It writes nothing when there is no address to take out, and leaves
    /// alone what is not a catalog, and a link, which 1.0.0 never read. The changed file replaces the old one whole,
    /// under the old one's permissions, and is on the disk before it does. A failure leaves the old file as it was.
    public static func forgetAddresses(in folder: URL) throws {
        let file = folder.appending(path: "catalog.json")
        guard let found = try? FileManager.default.attributesOfItem(atPath: file.path), found[.type] as? FileAttributeType == .typeRegular,
              let permissions = found[.posixPermissions],
              let changed = LegacyCatalog.withoutAddresses(try Data(contentsOf: file)) else { return }
        let fresh = folder.appending(path: ".catalog.\(UUID().uuidString)")
        do {
            guard FileManager.default.createFile(atPath: fresh.path, contents: nil, attributes: [.posixPermissions: permissions]) else {
                throw Refused(description: "\(folder.path) takes no new file")
            }
            let handle = try FileHandle(forWritingTo: fresh)
            defer { try? handle.close() }
            try handle.write(contentsOf: changed)
            guard fcntl(handle.fileDescriptor, F_FULLFSYNC) == 0, rename(fresh.path, file.path) == 0 else {
                throw Refused(description: "\(file.path) was not replaced: \(String(cString: strerror(errno)))")
            }
        } catch {
            try? FileManager.default.removeItem(at: fresh)
            throw error
        }
    }

    static func migrations(_ db: Database) throws -> [Migration] {
        try Row.fetchAll(db, sql: "SELECT * FROM migration ORDER BY id").map { row in
            let outcome: String? = row["outcome"]
            return Migration(
                at: Date(timeIntervalSince1970: row["at"]),
                folders: try JSONDecoder().decode([String].self, from: Data((row["folders"] as String).utf8)),
                outcome: outcome == "carried" ? .carried : outcome == "failed" ? .failed(row["failure"]) : .unfinished,
                accounts: row["accounts"], readingsAdded: row["readingsAdded"], readingsPresent: row["readingsPresent"],
                unread: try JSONDecoder().decode([String].self, from: Data((row["unread"] as String).utf8)))
        }
    }
}
