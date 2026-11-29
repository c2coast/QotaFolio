import Foundation
import Kit
import QotaFolioCore
import QotaFolioKit

/// A scenario's accounts and polls in the store of the lab's own lane, so `qota` reads them as it reads
/// the app's.
public enum FixtureHistoryStore {
    /// The accounts replace the store's. Each poll goes in as a scheduled asking that ended in its
    /// reading, after each account's earlier history is removed, so a second launch of the lab writes
    /// the same store.
    public static func write(accounts: [AccountConfig], polls: [QotaFolioModel.AccountID: [UsageSnapshot]], to file: URL) async throws {
        let recorder = try Recorder(file: file)
        try await recorder.setAccounts(accounts.map { Kit.Account($0) })
        for (id, snapshots) in polls.sorted(by: { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }) {
            try await recorder.forget(Kit.AccountID(id))
            for snapshot in snapshots {
                let asking = Asking(account: Kit.AccountID(id), at: snapshot.fetchedAt, trigger: .scheduled, took: .zero,
                                    outcome: .reading(SentReading(snapshot, of: id)))
                try await recorder.record(asking, answer: nil)
            }
        }
        try recorder.close()
    }
}
