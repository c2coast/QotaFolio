import Foundation
import Testing

/// The hand-written files of `LegacyBooks` against what version 1.0.0's own encoders wrote for the
/// accounts and the polls of `Upgrade`. The bytes below are their output, whole; the encoders are not in the tree.
@Suite("1.0.0's files, written by hand")
struct LegacyBooksTests {
    static let catalog = #"{"accounts":[{"credentialReference":"account\/00000000-0000-4000-8000-00000000000A","displayOrder":0,"id":{"rawValue":"00000000-0000-4000-8000-00000000000A"},"name":"Work","provider":"anthropic","providerIdentity":{"accountKey":"acct-1","emailAddress":"person@example.com","organizationKey":"org-1"},"status":"connected"},{"credentialReference":"account\/00000000-0000-4000-8000-00000000000B","displayOrder":1,"failedRevision":{"rawValue":"00000000-0000-4000-8000-0000000000C0"},"id":{"rawValue":"00000000-0000-4000-8000-00000000000B"},"name":"Home","provider":"openai","status":"needsReauthentication"}],"schemaVersion":1}"#

    static let trace = #"{"accounts":[{"account":{"rawValue":"00000000-0000-4000-8000-00000000000A"},"lastRecordedAt":1764002400,"windows":[{"completed":[],"currentOpenedAt":1763996400,"currentResetsAt":1764014400,"key":"session","lastObservedAt":1764002400,"lastUsedBasisPoints":1400,"occurrenceMaximumUsedBasisPoints":1400,"period":{"session":{}},"sampleTimes":[1764000000,1764001200,1764002400],"sampleUsedBasisPoints":[1000,1200,1400],"weeklyUsedBasisPointsAtOpen":4000},{"completed":[],"currentOpenedAt":1763654401,"currentResetsAt":1764259201,"key":"weekly","lastObservedAt":1764002400,"lastUsedBasisPoints":4300,"occurrenceMaximumUsedBasisPoints":4300,"period":{"weekly":{}},"sampleTimes":[1764000000,1764001200,1764002400],"sampleUsedBasisPoints":[4000,4150,4300],"weeklyUsedBasisPointsAtOpen":4000}]}],"schemaVersion":1}"#

    static let snapshots = #"{"accounts":[{"account":{"rawValue":"00000000-0000-4000-8000-00000000000A"},"credits":{"count":7,"dollars":0.7},"extraUsage":{"currency":"USD","isEnabled":true,"monthlyLimit":50,"usedCredits":12.5,"utilization":25},"fetchedAt":1764002400,"planName":"Max 5x","provider":"anthropic","readings":[{"period":{"session":{}},"resetsAt":1764014400,"usedPercent":14},{"period":{"weekly":{}},"resetsAt":1764259201,"severity":"warning","usedPercent":43}]}],"schemaVersion":1}"#

    @Test("The trace and the snapshots are the documents 1.0.0 wrote")
    func asWritten() throws {
        let polls = (0..<3).map { Upgrade.poll($0) }
        #expect(try Self.document(LegacyBooks.trace(polls)) == Self.document(Data(Self.trace.utf8)))
        #expect(try Self.document(LegacyBooks.snapshots(polls)) == Self.document(Data(Self.snapshots.utf8)))
    }

    @Test("The catalog is the document 1.0.0 wrote")
    func catalogAsWritten() throws {
        #expect(try Self.document(LegacyBooks.catalog(Upgrade.accounts, addresses: Upgrade.addresses)) == Self.document(Data(Self.catalog.utf8)))
    }

    static func document(_ data: Data) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: data) as? NSDictionary)
    }
}
