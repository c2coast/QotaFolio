import Foundation
internal import GRDB
import Kit
import OSLog
@testable import QotaFolioKit
@testable import Store
import Testing

/// What the app does with each `Spent` the hub hands it: the record keeps it in the store, and a store that has closed
/// keeps nothing and throws nothing, so a post that arrives during the quit or after Uninstall closed the store costs
/// that post alone. The dollars are halves, which a double holds exactly.
@Suite("The record keeps what a post spent")
struct KeepTests {
    @Test("A post's dollars go into the store, and a post after the store closed is logged and kept nowhere")
    @MainActor func keeps() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "keep-\(UUID().uuidString)/history.sqlite")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let record = try await UsageRecord.open(Recorder(file: file), now: { Date(timeIntervalSince1970: 1_764_000_000) },
                                                log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "collector"))
        let spent = Spent(at: Date(timeIntervalSince1970: 1_764_000_000), week: ResetTime(Date(timeIntervalSince1970: 1_764_499_980)),
                          dollars: ["claude-opus-5-5": 0.5], finished: [])
        await record.keep(spent)
        await record.close()
        await record.keep(spent)
        let reader = try Recorder(readingOnly: file)
        #expect(try await reader.db.read { try Double.fetchOne($0, sql: "SELECT sum(usd) FROM spend") } == 0.5)
        try reader.close()
    }
}
