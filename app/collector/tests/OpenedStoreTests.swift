import Foundation
import OSLog
@testable import QotaFolioKit
import Testing

/// A launch on a file that is no store. The app then runs with no store, and the file is the person's: it can be a store
/// that was damaged, which somebody may still save.
@Suite("A store that does not open")
struct OpenedStoreTests {
    @Test("It is no store, and the file is left as it was, byte for byte")
    func leftAlone() async throws {
        let store = try Stores.new()
        defer { Stores.remove(store) }
        let junk = Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        try junk.write(to: store)
        let opened = await UsageRecord.opened(store: store, now: { Date(timeIntervalSince1970: 1_764_000_000) },
                                              log: Logger(subsystem: "net.c2coast.QotaFolio.tests", category: "collector"))
        #expect(opened == nil)
        #expect(try Data(contentsOf: store) == junk)
    }
}
