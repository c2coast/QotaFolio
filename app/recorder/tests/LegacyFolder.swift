import Foundation
import Kit
import QotaFolioModel

/// A folder of version 1.0.0's files in a temporary folder, written by 1.0.0's own encoders as the app
/// wrote them, and a store beside it.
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
        var traces = UsageTraceBook(), snapshots = UsageSnapshotBook()
        for (account, snapshot) in polls {
            snapshots.record(PersistedUsageSnapshot(account: account, snapshot: snapshot))
            traces.observe(snapshot, for: account)
        }
        try write("usage-history.json", UsageHistoryCodec.encode(traces, for: .traces)!)
        try write("usage-snapshots.json", UsageHistoryCodec.encode(snapshots, for: .snapshots)!)
    }

    func writeCatalog(_ accounts: [AccountConfig]) throws {
        try write("catalog.json", AccountCatalogCodec.encode(accounts.map(AccountRecord.init(config:))))
    }

    func write(_ name: String, _ data: Data) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appending(path: name))
    }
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
