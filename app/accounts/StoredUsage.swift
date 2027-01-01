import Foundation
import Kit
import Store

/// The store as `qota` reads it, opened to read only: the accounts by the app's own rule, and while
/// they are loaded, each account's recent readings and its newest asking, and, for a
/// launch or for the drawing board, the record of work. The command reads it once, and the stage's test reads a recording's store
/// through it as the command does.
public nonisolated struct StoredUsage: Sendable {
    public let accounts: StoredAccounts
    public let readings: [[SentReading]]
    public let askings: [Asking]
    /// The record of work since the time asked for. Nil when none was asked for, or the accounts are not loaded.
    public let work: WorkRecord?
    /// The turns on record since that time, when they were asked for.
    public let runs: [Run]

    /// Throws when the store does not open or does not read. The readings are read only once the
    /// accounts are loaded, so a store that cannot say its accounts is refused for that reason alone. With a
    /// `workSince` the record of work is read from that time, and with nil none of it is. `turns` asks for the turns too.
    public init(readingOnly store: URL, workSince: Date?, turns: Bool = false) async throws {
        let recorder = try Recorder(readingOnly: store)
        accounts = StoredAccounts(try await recorder.accounts())
        if case .loaded = accounts {
            readings = try await recorder.recentReadings()
            askings = try await recorder.newestAskings()
            if let workSince {
                work = try await recorder.work(since: workSince)
                runs = turns ? try await recorder.runs(since: workSince) : []
            } else {
                (work, runs) = (nil, [])
            }
        } else {
            (readings, askings, work, runs) = ([], [], nil, [])
        }
        try recorder.close()
    }

    /// The accounts the person hid: not listed, but still real when a session's account is worked out.
    public func hidden(_ hidden: Set<AccountID>) -> [Account] {
        guard case .loaded(let listed) = accounts else { return [] }
        return listed.filter { hidden.contains($0.id) }
    }

    public func visible(hiding hidden: Set<AccountID>) -> [Account] {
        guard case .loaded(let listed) = accounts else { return [] }
        return listed.filter { !hidden.contains($0.id) }
    }
}
