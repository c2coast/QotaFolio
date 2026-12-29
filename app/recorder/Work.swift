import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// The record of work since a moment.
    public func work(since start: Date) async throws -> WorkRecord {
        fatalError("the reader's piece writes this")
    }
}
