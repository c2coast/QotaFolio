import Foundation
import Kit

/// A folder of version 1.0.0's files in a temporary folder, written as the app wrote them, and a store
/// beside it.
struct LegacyFolder {
    let root: URL
    var folder: URL { root.appending(path: "1.0.0", directoryHint: .isDirectory) }
    var store: URL { root.appending(path: "history.sqlite") }

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "recorder-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    /// The polls, in order, as the app recorded them: each into the trace and as the account's last snapshot.
    func writeBooks(_ polls: [SentReading]) throws {
        try write("usage-history.json", LegacyBooks.trace(polls))
        try write("usage-snapshots.json", LegacyBooks.snapshots(polls))
    }

    /// The catalog of the accounts given, each sign-in named from its account's id unless `signIns` names it from
    /// another's, and each account's email address where `addresses` has one.
    func writeCatalog(_ accounts: [Account], signIns: [AccountID: AccountID] = [:], addresses: [AccountID: String] = [:]) throws {
        try write("catalog.json", LegacyBooks.catalog(accounts, signIns: signIns, addresses: addresses))
    }

    func write(_ name: String, _ data: Data) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: name))
    }
}

/// Version 1.0.0's catalog and its two books of history, written by hand as its encoders wrote them, the
/// books for polls of the account's session and week that fall inside one occurrence of each. 1.0.0's
/// encoders are gone from the tree. `LegacyBooksTests` holds what they wrote for `Upgrade`, byte for
/// byte, and checks these files against it.
enum LegacyBooks {
    /// The catalog as written, whether or not it keeps 1.0.0's rules, so a test can write one that breaks them.
    static func catalog(_ accounts: [Account], signIns: [AccountID: AccountID] = [:], addresses: [AccountID: String] = [:]) throws -> Data {
        let rows: [[String: Any]] = accounts.map { account in
            var row: [String: Any] = [
                "credentialReference": "account/\(signIns[account.id, default: account.id].rawValue)", "displayOrder": account.order,
                "id": ["rawValue": account.id.rawValue], "name": account.name, "provider": account.provider.rawValue,
            ]
            switch account.status {
            case .connected:
                row["status"] = "connected"
            case .needsSignIn(let revision):
                row["status"] = "needsReauthentication"
                if let revision { row["failedRevision"] = ["rawValue": revision] }
            }
            if let identity = account.identity {
                var value: [String: Any] = ["accountKey": identity.accountKey]
                if let organization = identity.organizationKey { value["organizationKey"] = organization }
                if let email = addresses[account.id] { value["emailAddress"] = email }
                row["providerIdentity"] = value
            }
            return row
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": rows], options: [.sortedKeys])
    }

    static func trace(_ polls: [SentReading]) throws -> Data {
        let accounts: [[String: Any]] = byAccount(polls).map { polls in
            let weekAtOpen = used(.week, in: polls[0])
            let windows: [[String: Any]] = polls[0].limits.map { limit in
                let (key, length) = window(limit.kind)
                let samples = polls.map { (seconds($0.at), used(limit.kind, in: $0)!) }
                var window: [String: Any] = [
                    "completed": [Any](), "key": key, "period": [key: [String: Any]()],
                    "lastObservedAt": samples.last!.0, "lastUsedBasisPoints": samples.last!.1,
                    "occurrenceMaximumUsedBasisPoints": samples.map(\.1).max()!,
                    "sampleTimes": samples.map(\.0), "sampleUsedBasisPoints": samples.map(\.1),
                ]
                if let reset = limit.resets.map(seconds) {
                    window["currentResetsAt"] = reset
                    window["currentOpenedAt"] = reset - length
                }
                if let weekAtOpen { window["weeklyUsedBasisPointsAtOpen"] = weekAtOpen }
                return window
            }
            return ["account": ["rawValue": polls[0].account.rawValue], "lastRecordedAt": seconds(polls.last!.at), "windows": windows]
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": accounts], options: [.sortedKeys])
    }

    /// Each account's last poll. A reading does not say its provider, which the app reads from the catalog, so every
    /// poll here is written as Anthropic's.
    static func snapshots(_ polls: [SentReading]) throws -> Data {
        let accounts: [[String: Any]] = byAccount(polls).map { polls in
            let poll = polls.last!
            var entry: [String: Any] = [
                "account": ["rawValue": poll.account.rawValue], "fetchedAt": seconds(poll.at), "provider": "anthropic",
                "readings": poll.limits.map { limit in
                    var reading: [String: Any] = ["period": [window(limit.kind).key: [String: Any]()], "usedPercent": limit.used]
                    if let reset = limit.resets { reading["resetsAt"] = seconds(reset) }
                    if let severity = limit.severity { reading["severity"] = severity.rawValue }
                    return reading
                },
            ]
            if let plan = poll.plan { entry["planName"] = plan }
            if let extra = poll.extraUsage {
                var value: [String: Any] = ["isEnabled": extra.isEnabled, "usedCredits": extra.usedCredits]
                if let limit = extra.monthlyLimit { value["monthlyLimit"] = limit }
                if let utilization = extra.utilization { value["utilization"] = utilization }
                if let currency = extra.currency { value["currency"] = currency }
                entry["extraUsage"] = value
            }
            if let credits = poll.credits {
                entry["credits"] = credits.dollars.map { ["count": credits.count, "dollars": $0] } ?? ["count": credits.count]
            }
            return entry
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": accounts], options: [.sortedKeys])
    }

    /// Each account's polls in order, the accounts in the order they were first polled.
    private static func byAccount(_ polls: [SentReading]) -> [[SentReading]] {
        polls.reduce(into: []) { accounts, poll in
            if let index = accounts.firstIndex(where: { $0[0].account == poll.account }) {
                accounts[index].append(poll)
            } else {
                accounts.append([poll])
            }
        }
    }

    /// 1.0.0's word for a limit, and the seconds its window lasts.
    private static func window(_ kind: Limit.Kind) -> (key: String, length: Int) {
        switch kind {
        case Limit.Kind(model: nil, period: .session): ("session", 5 * 3600)
        case .week: ("weekly", 7 * 86400)
        default: preconditionFailure("the hand-written books keep the account's own session and week")
        }
    }

    /// How much of a limit a poll says is used, in hundredths of a percent.
    private static func used(_ kind: Limit.Kind, in poll: SentReading) -> Int? {
        poll.limits.first { $0.kind == kind }.map { Int(($0.used * 100).rounded()) }
    }

    static func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded(.down)) }
}

/// Two accounts of a person upgrading: one connected, named by its provider, with three polls twenty
/// minutes apart; one that needs a new sign-in after a refused revision, never polled.
enum Upgrade {
    static let start = Date(timeIntervalSince1970: 1_764_000_000)
    static let work = AccountID("00000000-0000-4000-8000-00000000000A")
    static let home = AccountID("00000000-0000-4000-8000-00000000000B")
    static let revision = "00000000-0000-4000-8000-0000000000C0"

    static let accounts = [
        Account(id: work, provider: .anthropic, name: "Work", order: 0, status: .connected,
                identity: .init(accountKey: "acct-1", organizationKey: "org-1")),
        Account(id: home, provider: .openai, name: "Home", order: 1, status: .needsSignIn(failedRevision: revision), identity: nil),
    ]

    /// The email address 1.0.0 kept beside Work's identity.
    static let addresses = [work: "person@example.com"]

    /// The week resets three days on and a second, as a provider sends it; the session four hours on.
    static func poll(_ k: Int, of account: AccountID = work) -> SentReading {
        SentReading(
            account: account, at: start + Double(k) * 1200,
            limits: [
                .init(kind: Limit.Kind(model: nil, period: .session), used: 10 + 2 * Double(k), resets: start + 4 * 3600),
                .init(kind: .week, used: 40 + 1.5 * Double(k), resets: start + 3 * 86400 + 1, severity: k == 2 ? .warning : .normal),
            ],
            plan: "Max 5x",
            extraUsage: SentReading.ExtraUsage(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: 25, currency: "USD"),
            credits: SentReading.Credits(count: 7, dollars: 0.7))
    }

    static func write(into folder: LegacyFolder) throws {
        try folder.writeCatalog(accounts, addresses: addresses)
        try folder.writeBooks((0..<3).map { poll($0) })
    }
}
