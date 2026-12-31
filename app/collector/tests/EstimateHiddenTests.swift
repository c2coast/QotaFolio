import Foundation
import Kit
import OSLog
@testable import QotaFolioKit
@testable import Store
import Testing

/// The app's side of a request for an estimate: the record answers it from its store, without the accounts that the person hid.
@Suite("The record answers for an estimate")
struct EstimateHiddenTests {
    @Test("An account that the person hid is not in the answer, and one that he sees is")
    @MainActor func hidden() async throws {
        let file = Scratch.place("estimate").appending(path: "history.sqlite"), now = Date(timeIntervalSince1970: 1_764_000_000)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let recorder = try Recorder(file: file), (home, work) = (AccountID("home"), AccountID("work"))
        try await recorder.setAccounts([home, work].enumerated().map { Account(id: $1, provider: .anthropic, name: $1.rawValue.capitalized, order: $0, status: .connected, identity: nil) })
        let record = try await UsageRecord.open(recorder, now: { now }, log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "collector"))
        let ask = try EstimateAsk(json: Data(#"{"agents": "6 opus high 60"}"#.utf8))
        guard case .said(let all) = await record.estimate(ask, from: nil, hiding: []), case .said(let one) = await record.estimate(ask, from: nil, hiding: [work]) else {
            Issue.record("not answered")
            return
        }
        #expect(all.contains("Home (Claude)") && all.contains("Work (Claude)"))
        #expect(one.contains("Home (Claude)") && !one.contains("Work"))
        await record.close()
    }
}
