import Foundation
import Kit
import Testing

/// A reading holds one limit of each kind. A provider can send two rows of one kind, as Claude sends
/// a model's week for each surface; of the two, the one more used stands, in the place the first was
/// sent, as version 1.4.0's parsers kept it. Each expected value is worked by hand.
@Suite("One limit of a kind")
struct OneOfAKindTests {
    let account = AccountID("00000000-0000-4000-8000-00000000000A")
    let t = Date(timeIntervalSince1970: 1_764_000_000)

    @Test("Of two Fable weeks at 30 and 95 percent, the 95 stands, where the first was sent, and the card has one Fable row")
    func theMoreUsedStands() {
        let resets = t + 3 * 86400
        let sent = SentReading(account: account, at: t, limits: [
            SentReading.Limit(kind: .week, used: 40, resets: resets),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 30, resets: resets, severity: .normal),
            SentReading.Limit(kind: Limit.Kind(model: nil, period: .session), used: 12, resets: t + 3600),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 95, resets: resets + 60, severity: .critical),
        ])
        #expect(sent.limits == [
            SentReading.Limit(kind: .week, used: 40, resets: resets),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 95, resets: resets + 60, severity: .critical),
            SentReading.Limit(kind: Limit.Kind(model: nil, period: .session), used: 12, resets: t + 3600),
        ])
        #expect(sent.reading.limit(.modelWeek("Fable"))?.used == Percent(basisPoints: 9_500))
    }

    @Test("Of two alike, the first stands; a label and a model of one name, and one label over two periods, are each two limits")
    func whatIsOneKind() {
        let sent = SentReading(account: account, at: t, limits: [
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .week), used: 50, resets: t + 60),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .session), used: 80, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Fable", period: .week), used: 7, resets: nil),
            SentReading.Limit(kind: .modelWeek("Fable"), used: 63, resets: nil),
            SentReading.Limit(kind: Limit.Kind(label: "Spark", period: .week), used: 50, resets: t + 120),
        ])
        #expect(sent.limits.map(\.resets) == [t + 60, nil, nil, nil])
        #expect(sent.limits.count == 4)
    }

    @Test("A reading built of two weeks holds the one more used")
    func aReadingToo() {
        let reading = Reading(account: account, at: t, limits: [
            Limit(kind: .week, used: Percent(basisPoints: 2_000)!, resets: nil),
            Limit(kind: .week, used: Percent(basisPoints: 6_000)!, resets: nil),
        ])
        #expect(reading.limits == [Limit(kind: .week, used: Percent(basisPoints: 6_000)!, resets: nil)])
    }
}
