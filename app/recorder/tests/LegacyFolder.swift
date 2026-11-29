import Foundation
import Kit
import QotaFolioModel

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
    func writeBooks(_ polls: [(QotaFolioModel.AccountID, UsageSnapshot)]) throws {
        try write("usage-history.json", LegacyBooks.trace(polls))
        try write("usage-snapshots.json", LegacyBooks.snapshots(polls))
    }

    func writeCatalog(_ accounts: [AccountConfig]) throws {
        try write("catalog.json", LegacyBooks.catalog(accounts))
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
    static func catalog(_ accounts: [AccountConfig]) throws -> Data {
        let rows: [[String: Any]] = accounts.map { account in
            var row: [String: Any] = [
                "credentialReference": account.credentialReference.rawValue, "displayOrder": account.displayOrder,
                "id": ["rawValue": account.id.rawValue.uuidString], "name": account.name, "provider": account.provider.rawValue,
            ]
            switch account.authorizationState {
            case .connected:
                row["status"] = "connected"
            case .needsReauthentication(let revision):
                row["status"] = "needsReauthentication"
                if let revision { row["failedRevision"] = ["rawValue": revision.rawValue.uuidString] }
            }
            if let identity = account.providerIdentity {
                var value: [String: Any] = ["accountKey": identity.accountKey]
                if let organization = identity.organizationKey { value["organizationKey"] = organization }
                if let email = identity.emailAddress { value["emailAddress"] = email }
                row["providerIdentity"] = value
            }
            return row
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": rows], options: [.sortedKeys])
    }

    static func trace(_ polls: [(QotaFolioModel.AccountID, UsageSnapshot)]) throws -> Data {
        var order: [QotaFolioModel.AccountID] = [], by: [QotaFolioModel.AccountID: [UsageSnapshot]] = [:]
        for (account, snapshot) in polls {
            if by[account] == nil { order.append(account) }
            by[account, default: []].append(snapshot)
        }
        let accounts: [[String: Any]] = order.map { account in
            let snapshots = by[account]!
            let weekAtOpen = snapshots[0].weekly.map { basisPoints($0.usedPercent) }
            let windows: [[String: Any]] = snapshots[0].readings.map { reading in
                precondition(reading.scope == nil, "the hand-written trace keeps the account's own limits")
                let (key, length): (String, Int) = switch reading.period {
                case .session: ("session", 5 * 3600)
                case .weekly: ("weekly", 7 * 86400)
                case .other: preconditionFailure("the hand-written trace keeps the session and the week")
                }
                let samples = snapshots.map { snapshot in
                    (seconds(snapshot.fetchedAt), basisPoints(snapshot.readings.first { $0.id == reading.id }!.window.usedPercent))
                }
                var window: [String: Any] = [
                    "completed": [Any](), "key": key, "period": [key: [String: Any]()],
                    "lastObservedAt": samples.last!.0, "lastUsedBasisPoints": samples.last!.1,
                    "occurrenceMaximumUsedBasisPoints": samples.map(\.1).max()!,
                    "sampleTimes": samples.map(\.0), "sampleUsedBasisPoints": samples.map(\.1),
                ]
                if let reset = reading.window.resetsAt.map(seconds) {
                    window["currentResetsAt"] = reset
                    window["currentOpenedAt"] = reset - length
                }
                if let weekAtOpen { window["weeklyUsedBasisPointsAtOpen"] = weekAtOpen }
                return window
            }
            return ["account": ["rawValue": account.rawValue.uuidString], "lastRecordedAt": seconds(snapshots.last!.fetchedAt), "windows": windows]
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": accounts], options: [.sortedKeys])
    }

    static func snapshots(_ polls: [(QotaFolioModel.AccountID, UsageSnapshot)]) throws -> Data {
        var order: [QotaFolioModel.AccountID] = [], last: [QotaFolioModel.AccountID: UsageSnapshot] = [:]
        for (account, snapshot) in polls {
            if last[account] == nil { order.append(account) }
            last[account] = snapshot
        }
        let accounts: [[String: Any]] = order.map { account in
            let snapshot = last[account]!
            var entry: [String: Any] = [
                "account": ["rawValue": account.rawValue.uuidString], "fetchedAt": seconds(snapshot.fetchedAt),
                "provider": snapshot.provider.rawValue,
                "readings": snapshot.readings.map { reading in
                    var limit: [String: Any] = ["period": period(reading.period), "usedPercent": reading.window.usedPercent]
                    if let scope = reading.scope { limit["scope"] = scope }
                    if let reset = reading.window.resetsAt { limit["resetsAt"] = seconds(reset) }
                    if let severity = reading.window.severity { limit["severity"] = "\(severity)" }
                    return limit
                },
            ]
            if let plan = snapshot.planName { entry["planName"] = plan }
            if let extra = snapshot.extraUsage {
                var value: [String: Any] = ["isEnabled": extra.isEnabled, "usedCredits": extra.usedCredits]
                if let limit = extra.monthlyLimit { value["monthlyLimit"] = limit }
                if let utilization = extra.utilization { value["utilization"] = utilization }
                if let currency = extra.currency { value["currency"] = currency }
                entry["extraUsage"] = value
            }
            if let credits = snapshot.credits {
                entry["credits"] = credits.dollars.map { ["count": credits.count, "dollars": $0] } ?? ["count": credits.count]
            }
            return entry
        }
        return try JSONSerialization.data(withJSONObject: ["schemaVersion": 1, "accounts": accounts], options: [.sortedKeys])
    }

    static func period(_ period: UsagePeriod) -> [String: Any] {
        switch period {
        case .session: ["session": [String: Any]()]
        case .weekly: ["weekly": [String: Any]()]
        case .other(let seconds): ["other": ["seconds": seconds]]
        }
    }

    static func seconds(_ date: Date) -> Int { Int(date.timeIntervalSince1970.rounded(.down)) }
    static func basisPoints(_ percent: Double) -> Int { Int((percent * 100).rounded()) }
}

/// Two accounts of a person upgrading: one connected, named by its provider, with three polls twenty
/// minutes apart; one that needs a new sign-in after a refused revision, never polled.
enum Upgrade {
    static let start = Date(timeIntervalSince1970: 1_764_000_000)
    static let work = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000A")!)
    static let home = QotaFolioModel.AccountID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-00000000000B")!)
    static let revision = CredentialRevision(rawValue: UUID(uuidString: "00000000-0000-4000-8000-0000000000C0")!)

    static let accounts = [
        AccountConfig(id: work, name: "Work", provider: .anthropic, credentialReference: CredentialReference(accountID: work), displayOrder: 0,
                      authorizationState: .connected,
                      providerIdentity: ProviderAccountIdentity(accountKey: "acct-1", organizationKey: "org-1", emailAddress: "person@example.com")),
        AccountConfig(id: home, name: "Home", provider: .openai, credentialReference: CredentialReference(accountID: home), displayOrder: 1,
                      authorizationState: .needsReauthentication(failedRevision: revision)),
    ]

    /// The week resets three days on and a second, as a provider sends it; the session four hours on.
    static func poll(_ k: Int) -> UsageSnapshot {
        UsageSnapshot(
            provider: .anthropic,
            readings: [
                UsageReading(scope: nil, period: .session, window: UsageWindow(usedPercent: 10 + 2 * Double(k), resetsAt: start + 4 * 3600, severity: nil)),
                UsageReading(scope: nil, period: .weekly, window: UsageWindow(usedPercent: 40 + 1.5 * Double(k), resetsAt: start + 3 * 86400 + 1,
                                                                              severity: k == 2 ? .warning : .normal)),
            ],
            planName: "Max 5x",
            extraUsage: ExtraUsage(isEnabled: true, monthlyLimit: 50, usedCredits: 12.5, utilization: 25, currency: "USD"),
            credits: UsageCredits(count: 7, dollars: 0.7),
            fetchedAt: start + Double(k) * 1200)
    }

    static func write(into folder: LegacyFolder) throws {
        try folder.writeCatalog(accounts)
        try folder.writeBooks((0..<3).map { (work, poll($0)) })
    }
}
