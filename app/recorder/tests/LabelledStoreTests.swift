import Foundation
internal import GRDB
import Kit
@testable import Store
import Testing

/// The store's second migration: a labelled limit goes in and comes back the same, and the hash that says whether the store
/// holds a reading is the one its rows were written with. Each expected value is worked by hand.
@Suite("The store and the provider's own label")
struct LabelledStoreTests {
    let account = AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    /// A reading of the week and Fable's week, and the plan.
    var known: SentReading {
        SentReading(account: account, at: t, limits: [
            SentReading.Limit(kind: .week, used: 41, resets: t + 3 * 86400 + 1, severity: .normal),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
        ], plan: "Max 20x")
    }

    /// The hash of `known`, worked from the text that is hashed:
    /// `7:Max 20x,_,4:week,1:-,16:4044800000000000,16:41da4a1d60400000,6:normal,5:Fable,4:week,1:-,16:404f800000000000,1:-,_`.
    static let knownHash = "5b600eb4272dddbe389fe2777dd86cfb4a8d2a2711018d4f784abee785c8e9e4"

    @Test("A reading hashes as it always has, so one that the store holds is known again")
    func theHashStands() {
        #expect(Recorder.hash(known) == Self.knownHash)
    }

    /// Every scope beside one another: the week, a model's week, one label over two periods, a label
    /// that is a model's name, and a label over a length of its own with a severity.
    var labelled: SentReading {
        SentReading(account: account, at: t + 300, limits: [
            SentReading.Limit(kind: .week, used: 41.5, resets: t + 3 * 86400 + 1, severity: .normal),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .week), used: 12.25, resets: t + 86400),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .session), used: 80, resets: t + 3600, severity: .warning),
            SentReading.Limit(kind: Limit.Kind(label: "Fable", period: .week), used: 7, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Monthly design", period: .other(seconds: 30 * 86400)), used: 99.9, resets: nil, severity: .critical),
        ])
    }

    @Test("A labelled limit goes into the store and comes back the same, in the order sent")
    func roundTrip() async throws {
        let recorder = try Recorder(file: try Stores.new())
        let first = try await recorder.db.write { try Recorder.ingest(self.labelled, from: .poll, recordedAt: self.t, $0) }
        #expect(first.added)
        #expect(try await recorder.readings() == [[labelled]])
        #expect(try await recorder.recentReadings(of: account) == [labelled])
        let again = try await recorder.db.write { try Recorder.ingest(self.labelled, from: .poll, recordedAt: self.t, $0) }
        #expect(again.id == first.id && !again.added)

        // The same numbers with the label as a model are another reading.
        let asModel = SentReading(account: account, at: t + 300, limits: labelled.limits.map {
            guard case .labelled(let label) = $0.kind.scope else { return $0 }
            return SentReading.Limit(kind: Limit.Kind(model: label, period: $0.kind.period), used: $0.used, resets: $0.resets, severity: $0.severity)
        })
        #expect(Recorder.hash(asModel) != Recorder.hash(labelled))
    }
}
