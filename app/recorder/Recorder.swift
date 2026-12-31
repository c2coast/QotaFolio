import Foundation
internal import GRDB
import Kit

/// The one writer of `history.sqlite`: the accounts, every reading with the provider's answer whole but for the email addresses
/// in it, every asking and how it ended, the spans the app watched, what Claude Code work cost, each agent that finished, each
/// turn's run, each estimate of work with what the work took, and each migration from version 1.0.0.
///
/// Every write runs on the store's own queue, GRDB's writer, and the calls are `async`, so a caller on the main actor waits
/// without blocking it. A read-only store, as `qota` and the tools open it, reads beside the app's writer. A fall, a forecast or
/// whether a limit moved is worked out from what is here each time. One thing derived is kept, what the work of an estimate took,
/// because the runs that say it go after thirty days.
///
/// The Recorder reads no clock. Each write takes its time from the caller.
public nonisolated final class Recorder: Sendable {
    let db: any DatabaseWriter
    /// Why this opening could not take every email address it looks for out of the store's files, or could not write the
    /// store anew after a removal, so an address or an old row of a removed account may still be there. Nil says that it
    /// did, but for one limit: what an older version deleted
    /// after the store was last written anew can still be read in pages that it freed. Nil also for a store opened to
    /// read only, which is not cleaned.
    public let addressesLeft: (any Error)?

    /// Opens the store at the file, creating it and its folder when they are absent, and brings its
    /// tables up to this version. A new store is its owner's alone to read, as 1.0.0's files were: what
    /// it keeps is a person's own. SQLite gives the store's side files the store's own permissions.
    public convenience init(file: URL) throws {
        try self.init(file: file) { file in
            try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity ?? 0
        }
    }

    /// `room` says how many bytes are free on the disk that holds the store.
    init(file: URL, room: (URL) throws -> Int) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: file.path) {
            FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
        }
        var configuration = Configuration()
        // What a delete or an update frees is written over as it is freed. SQLite on a Mac starts at FAST, which writes over
        // a row inside a page that stays in use, and leaves a page that goes free as it was. Only ON writes over both.
        configuration.prepareDatabase { try $0.execute(sql: "PRAGMA secure_delete = ON") }
        // A launch does not wait for another program that reads the store. What needs the store alone is tried again at
        // the next opening. GRDB does this without being told, and it is said here so that a later GRDB with another
        // default cannot make an opening wait.
        configuration.busyMode = .immediateError
        db = try DatabasePool(path: file.path, configuration: configuration)
        try Self.schema.migrate(db)
        addressesLeft = Self.forgetAddresses(in: db) { try room(file) }
    }

    /// Opens a store to read only: one this version wrote, or one an earlier version wrote, as it stands.
    /// It never creates a file and never changes one. A table a later migration adds reads as empty in
    /// an earlier version's store, so `qota` and the tools read the installed app's store before that app
    /// has opened it once in this version.
    public init(readingOnly file: URL) throws {
        var configuration = Configuration()
        configuration.readonly = true
        addressesLeft = nil
        db = try DatabasePool(path: file.path, configuration: configuration)
        guard try db.read({ try !Self.schema.completedMigrations($0).isEmpty }) else {
            throw Refused(description: "\(file.path) is not a store of QotaFolio")
        }
    }

    /// Closes the store, so its files can be removed.
    public func close() throws {
        try db.close()
    }

    public struct Refused: Error, CustomStringConvertible {
        public let description: String
    }

    // MARK: - The accounts

    /// What the store says of the accounts. It tells a store that never held an account from one
    /// whose accounts were all removed, and a migration that failed or did not finish from both, so
    /// the sweep of the Keychain never runs on a list that was never read.
    public enum Accounts: Hashable, Sendable {
        /// No account was ever written, and no migration is left failed or unfinished.
        case neverHeld
        /// An account was written once. The list may now be empty.
        case held([Account])
        /// No account was ever written, and the newest migration failed, for this reason, or did not finish.
        case migrationUnsettled(String)
    }

    public func accounts() async throws -> Accounts {
        try await db.read(Self.accounts)
    }

    /// Replaces the accounts with this list, whole or not at all, and marks the store as having held
    /// accounts. Each is kept as given: its place, its name, its status, and its identity, in doubt or not.
    ///
    /// An account that the list leaves out is removed: its row goes, and the removal is noted in the same transaction. Its
    /// history stays until the caller finishes the removal, as Removals.swift says, so this write touches no reading.
    ///
    /// It returns once the list is on the disk, past the drive's own cache, as 1.0.0 wrote its catalog:
    /// the vault goes on only after the accounts it changed are kept. Every other write, the
    /// migration's too, runs at `synchronous = NORMAL`, which keeps a commit whole and may lose the
    /// newest to a power cut. An asking or a beat lost that way costs nothing, and a full sync for
    /// each would run all day.
    public func setAccounts(_ accounts: [Account]) async throws {
        try await db.writeWithoutTransaction { db in
            try db.execute(sql: "PRAGMA synchronous = FULL; PRAGMA fullfsync = ON")
            defer { try? db.execute(sql: "PRAGMA synchronous = NORMAL; PRAGMA fullfsync = OFF") }
            try db.inTransaction {
                try Self.setAccounts(accounts, db)
                return .commit
            }
        }
    }

    static func accounts(_ db: Database) throws -> Accounts {
        guard try Bool.fetchOne(db, sql: "SELECT heldAccounts FROM store") == true else {
            let newest = try Row.fetchOne(db, sql: "SELECT outcome, failure FROM migration ORDER BY id DESC LIMIT 1")
            guard let newest, newest["outcome"] as String? != "carried" else { return .neverHeld }
            return .migrationUnsettled(newest["failure"] ?? "the migration from 1.0.0 did not finish")
        }
        // A store an earlier version wrote, opened to read only, has no identity in doubt.
        let doubted = try db.tableExists("identityInDoubt") ? Set(String.fetchAll(db, sql: "SELECT account FROM identityInDoubt")) : []
        return .held(try Row.fetchAll(db, sql: "SELECT * FROM account ORDER BY position, id").map { row in
            let failed: String? = row["failedRevision"]
            let key: String? = row["identityAccount"]
            let id: String = row["id"]
            return Account(
                id: AccountID(id), provider: try word(Provider.self, row["provider"]), name: row["name"], order: row["position"],
                status: row["status"] == "connected" ? .connected : .needsSignIn(failedRevision: failed),
                identity: key.map { .init(accountKey: $0, organizationKey: row["identityOrganization"]) },
                identityInDoubt: key != nil && doubted.contains(id))
        })
    }

    static func setAccounts(_ accounts: [Account], _ db: Database) throws {
        try noteRemovals(notIn: accounts, db)
        try db.execute(sql: "DELETE FROM account")
        for account in accounts {
            let failed: String? = if case .needsSignIn(let revision) = account.status { revision } else { nil }
            let status = account.status == .connected ? "connected" : "needsSignIn"
            try db.execute(sql: """
                INSERT INTO account (id, provider, name, position, status, failedRevision, identityAccount, identityOrganization)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """, arguments: [account.id.rawValue, account.provider.rawValue, account.name, account.order, status, failed,
                                 account.identity?.accountKey, account.identity?.organizationKey])
        }
        try db.execute(sql: "DELETE FROM identityInDoubt")
        for account in accounts where account.identityInDoubt && account.identity != nil {
            try db.execute(sql: "INSERT INTO identityInDoubt (account) VALUES (?)", arguments: [account.id.rawValue])
        }
        try db.execute(sql: "UPDATE store SET heldAccounts = 1")
    }

    // MARK: - Watch spans

    /// The app is running and awake at this moment. A beat inside the newest span's reach extends it;
    /// a beat more than `gap` after its end opens a new span, so a sleep, a crash and a quit each end
    /// a span with no word of their own.
    public func beat(at moment: Date, gap: TimeInterval) async throws {
        let t = moment.timeIntervalSince1970
        try await db.write { db in
            if let last = try Row.fetchOne(db, sql: "SELECT id, \"end\" FROM watch ORDER BY \"end\" DESC LIMIT 1") {
                let end: Double = last["end"]
                if t <= end { return }
                if t - end <= gap {
                    try db.execute(sql: "UPDATE watch SET \"end\" = ? WHERE id = ?", arguments: [t, last["id"] as Int64])
                    return
                }
            }
            try db.execute(sql: "INSERT INTO watch (start, \"end\") VALUES (?, ?)", arguments: [t, t])
        }
    }

    /// Every span the app watched, oldest first.
    public func watchSpans() async throws -> [WatchSpan] {
        try await db.read { db in
            try Row.fetchAll(db, sql: "SELECT start, \"end\" FROM watch ORDER BY start").map {
                WatchSpan(from: Date(timeIntervalSince1970: $0["start"]), to: Date(timeIntervalSince1970: $0["end"]))
            }
        }
    }

    // MARK: - The tables

    /// A word the store keeps, read back into its closed set.
    static func word<Word: RawRepresentable>(_ type: Word.Type, _ raw: String) throws -> Word where Word.RawValue == String {
        guard let word = Word(rawValue: raw) else { throw Refused(description: "the store holds \(raw), which is not a \(Word.self)") }
        return word
    }

    /// The tables, migration by migration. Each one after "1" only adds tables of its own. So version 1.4.0, which knows
    /// "1" alone, still opens a store that a later build wrote, and a Mac can go back to it. One index is made outside
    /// the migrations, and `forgetAddressesInAnswers` says why.
    static let schema: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("1") { db in
            try db.execute(sql: """
                CREATE TABLE store (
                  one INTEGER PRIMARY KEY CHECK (one = 1),
                  heldAccounts INTEGER NOT NULL CHECK (heldAccounts IN (0, 1))
                ) STRICT;
                INSERT INTO store VALUES (1, 0);

                CREATE TABLE account (
                  id TEXT PRIMARY KEY NOT NULL,
                  provider TEXT NOT NULL,
                  name TEXT NOT NULL,
                  position INTEGER NOT NULL,
                  status TEXT NOT NULL CHECK (status IN ('connected', 'needsSignIn')),
                  failedRevision TEXT CHECK (failedRevision IS NULL OR status = 'needsSignIn'),
                  identityAccount TEXT,
                  identityOrganization TEXT CHECK (identityOrganization IS NULL OR identityAccount IS NOT NULL),
                  identityEmail TEXT CHECK (identityEmail IS NULL OR identityAccount IS NOT NULL)
                ) STRICT;

                CREATE TABLE reading (
                  id INTEGER PRIMARY KEY,
                  account TEXT NOT NULL,
                  at REAL NOT NULL,
                  recordedAt REAL NOT NULL,
                  source TEXT NOT NULL CHECK (source IN ('poll', 'legacyHistory', 'legacySnapshot')),
                  content TEXT NOT NULL,
                  plan TEXT,
                  extraEnabled INTEGER CHECK (extraEnabled IN (0, 1)),
                  extraMonthlyLimit REAL,
                  extraUsedCredits REAL CHECK ((extraUsedCredits IS NULL) = (extraEnabled IS NULL)),
                  extraUtilization REAL,
                  extraCurrency TEXT,
                  credits INTEGER,
                  creditsDollars REAL CHECK (creditsDollars IS NULL OR credits IS NOT NULL),
                  UNIQUE (account, source, at, content)
                ) STRICT;
                CREATE INDEX readingByAccount ON reading (account, at);

                CREATE TABLE readingLimit (
                  reading INTEGER NOT NULL REFERENCES reading (id) ON DELETE CASCADE,
                  position INTEGER NOT NULL,
                  model TEXT,
                  period TEXT NOT NULL CHECK (period IN ('week', 'session', 'other')),
                  seconds REAL CHECK ((seconds IS NOT NULL) = (period = 'other')),
                  used REAL NOT NULL,
                  resets REAL,
                  severity TEXT CHECK (severity IN ('normal', 'warning', 'critical')),
                  PRIMARY KEY (reading, position)
                ) STRICT;

                CREATE TABLE answer (
                  hash TEXT PRIMARY KEY NOT NULL,
                  bytes BLOB NOT NULL
                ) STRICT;

                CREATE TABLE asking (
                  id INTEGER PRIMARY KEY,
                  account TEXT NOT NULL,
                  at REAL NOT NULL,
                  trigger TEXT NOT NULL,
                  tookMilliseconds INTEGER NOT NULL CHECK (tookMilliseconds >= 0),
                  reading INTEGER REFERENCES reading (id),
                  reason TEXT,
                  answer TEXT REFERENCES answer (hash),
                  CHECK ((reading IS NULL) <> (reason IS NULL))
                ) STRICT;
                CREATE INDEX askingByAccount ON asking (account, at);
                CREATE INDEX askingByReading ON asking (reading);
                CREATE INDEX askingByAnswer ON asking (answer);

                CREATE TABLE watch (
                  id INTEGER PRIMARY KEY,
                  start REAL NOT NULL,
                  "end" REAL NOT NULL CHECK ("end" >= start)
                ) STRICT;

                CREATE TABLE migration (
                  id INTEGER PRIMARY KEY,
                  at REAL NOT NULL,
                  folders TEXT NOT NULL,
                  outcome TEXT CHECK (outcome IN ('carried', 'failed')),
                  failure TEXT CHECK ((failure IS NOT NULL) = (outcome IS 'failed')),
                  accounts INTEGER,
                  readingsAdded INTEGER,
                  readingsPresent INTEGER,
                  unread TEXT NOT NULL DEFAULT '[]'
                ) STRICT;
                """)
        }
        // A limit of a kind the app does not know has a table of its own, not a column of
        // `readingLimit`. Version 1.4.0 opens a store with this migration, because GRDB's migrator
        // passes over one it does not know, and it reads every limit of `readingLimit` as a known
        // kind: a labelled weekly limit there would be its week. In a table of its own, a labelled
        // limit is one 1.4.0 never reads, as its own parser never made one.
        migrator.registerMigration("2") { db in
            try db.execute(sql: """
                CREATE TABLE labelledLimit (
                  reading INTEGER NOT NULL REFERENCES reading (id) ON DELETE CASCADE,
                  position INTEGER NOT NULL,
                  label TEXT NOT NULL,
                  period TEXT NOT NULL CHECK (period IN ('week', 'session', 'other')),
                  seconds REAL CHECK ((seconds IS NOT NULL) = (period = 'other')),
                  used REAL NOT NULL,
                  resets REAL,
                  severity TEXT CHECK (severity IN ('normal', 'warning', 'critical')),
                  PRIMARY KEY (reading, position)
                ) STRICT;
                """)
        }
        // An account whose sign-in changed while the provider could not say whose it is. Its own table,
        // as the labelled limits have theirs, so the account table is as 1.4.0 made it: 1.4.0 opens the
        // store and rewrites the accounts as it always did, and the marks it never reads stay here. A
        // mark of an account that is gone is read as nothing and goes at the next write.
        migrator.registerMigration("3") { db in
            try db.execute(sql: """
                CREATE TABLE identityInDoubt (
                  account TEXT PRIMARY KEY NOT NULL
                ) STRICT;
                """)
        }
        // What Claude Code work cost, and each agent that finished. Their own tables, with no foreign key to
        // `account`: 1.4.0 rewrites the account table whole at each write, and the record keeps the
        // session's week and no account, so an account signed in later still has its earlier spend.
        migrator.registerMigration("4") { db in
            try db.execute(sql: """
                CREATE TABLE spend (
                  minute INTEGER NOT NULL,
                  week INTEGER NOT NULL,
                  model TEXT NOT NULL,
                  usd REAL NOT NULL,
                  PRIMARY KEY (minute, week, model)
                ) STRICT;

                CREATE TABLE agentRun (
                  agent TEXT PRIMARY KEY NOT NULL,
                  model TEXT NOT NULL,
                  effort TEXT,
                  startedAt REAL NOT NULL,
                  endedAt REAL NOT NULL CHECK (endedAt >= startedAt),
                  usd REAL NOT NULL CHECK (usd > 0)
                ) STRICT;
                """)
        }
        // The accounts whose removal is not finished, as Removals.swift says. An older version passes over the table and
        // leaves each note for this one. `id` keeps the order the accounts were removed in.
        migrator.registerMigration("5") { db in
            try db.execute(sql: """
                CREATE TABLE removal (
                  id INTEGER PRIMARY KEY,
                  account TEXT NOT NULL UNIQUE
                ) STRICT;
                """)
        }
        // One turn of one loop, which Kit's `Run` says column by column, and Runs.swift writes. It names no account, and of a
        // brief it holds the length alone. `kind`, `opened` and `outcome` are words with no check, because a later build may
        // write a new one, and this one reads it as unknown.
        migrator.registerMigration("6") { db in
            try db.execute(sql: """
                CREATE TABLE run (
                  turn TEXT PRIMARY KEY NOT NULL,
                  agent TEXT NOT NULL,
                  conversation TEXT NOT NULL,
                  parent TEXT,
                  kind TEXT NOT NULL,
                  type TEXT,
                  workflow TEXT,
                  background INTEGER,
                  opened TEXT,
                  whole INTEGER NOT NULL,
                  model TEXT NOT NULL,
                  effort TEXT,
                  startedAt REAL NOT NULL,
                  endedAt REAL NOT NULL,
                  outcome TEXT,
                  requests INTEGER NOT NULL,
                  first INTEGER NOT NULL,
                  last INTEGER NOT NULL,
                  input INTEGER NOT NULL,
                  written5m INTEGER NOT NULL,
                  written1h INTEGER NOT NULL,
                  read INTEGER NOT NULL,
                  output INTEGER NOT NULL,
                  answerChars INTEGER,
                  parentAtStart INTEGER,
                  parentAtEnd INTEGER,
                  briefChars INTEGER
                ) STRICT;
                CREATE INDEX runByEnd ON run (endedAt);
                """)
        }
        // An estimate of work and what it took, as Kit's `EstimateRow` says column by column. It names no account and holds no word of the work. With AUTOINCREMENT a
        // number that a Claude holds never comes to mean another estimate. By the index a post's write finds the few unsettled rows without reading the whole table.
        migrator.registerMigration("7") { db in
            try db.execute(sql: """
                CREATE TABLE estimate (
                  number INTEGER PRIMARY KEY AUTOINCREMENT,
                  at REAL NOT NULL, loop TEXT, said TEXT NOT NULL, overAt REAL, took TEXT
                ) STRICT;
                CREATE INDEX estimateUnsettled ON estimate (at) WHERE loop IS NOT NULL OR took IS NULL;
                """)
        }
        return migrator
    }()
}
