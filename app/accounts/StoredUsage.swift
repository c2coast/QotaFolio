import Foundation
import Kit
import QotaFolioModel
import Store

/// The store as `qota` reads it, opened to read only: the accounts by the app's own rule, and while
/// they are loaded, each account's recent readings, its newest reading and its newest asking. The
/// command reads it once, and the stage's test reads a recording's store through it as the command does.
public nonisolated struct StoredUsage: Sendable {
    public let accounts: StoredAccounts
    public let readings: [[SentReading]]
    public let newest: [SentReading]
    public let askings: [Asking]

    /// Throws when the store does not open or does not read. The readings are read only once the
    /// accounts are loaded, so a store that cannot say its accounts is refused for that reason alone.
    public init(readingOnly store: URL) async throws {
        let recorder = try Recorder(readingOnly: store)
        accounts = StoredAccounts(try await recorder.accounts())
        if case .loaded = accounts {
            readings = try await recorder.recentReadings()
            newest = try await recorder.newestReadings()
            askings = try await recorder.newestAskings()
        } else {
            (readings, newest, askings) = ([], [], [])
        }
        try recorder.close()
    }

    /// The accounts the person hid: not listed, but still real when a session's account is worked out.
    public func hidden(_ hidden: Set<QotaFolioModel.AccountID>) -> [Kit.Account] {
        guard case .loaded(let listed) = accounts else { return [] }
        return listed.filter { hidden.contains($0.id) }.map { Kit.Account($0) }
    }

    public func visible(hiding hidden: Set<QotaFolioModel.AccountID>) -> [Kit.Account] {
        guard case .loaded(let listed) = accounts else { return [] }
        return listed.filter { !hidden.contains($0.id) }.map { Kit.Account($0) }
    }
}
