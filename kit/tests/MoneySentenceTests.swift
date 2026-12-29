import Foundation
import Kit
import Testing

/// The account's own money, one case for each sentence. The amounts of the first two are the `face`
/// recording's: Anthropic's extra usage of 1240 pence against 15000, and ChatGPT's 796 credits at four
/// cents each. A dollar is "$" alone only where it is the person's own, as in the United States.
@Suite("The account's money")
struct MoneySentenceTests {
    static func spend(_ extraUsage: SentReading.ExtraUsage? = nil, _ credits: SentReading.Credits? = nil, _ locale: String = "en_US") -> String? {
        AccountNow(HandAccount.signedIn, readings: [HandAccount.reading(extraUsage: extraUsage, credits: credits)], asked: nil,
                   words: TimeWords(locale: Locale(identifier: locale), timeZone: TimeZone(identifier: "UTC")!, now: HandAccount.moment)).spend
    }

    static func extra(_ limit: Double?, isEnabled: Bool = true, currency: String? = "GBP") -> SentReading.ExtraUsage {
        SentReading.ExtraUsage(isEnabled: isEnabled, monthlyLimit: limit, usedCredits: 12.4, utilization: 8.27, currency: currency)
    }

    static let credits = SentReading.Credits(count: 796, dollars: 31.84)

    @Test("Extra usage against its monthly limit comes first, in the reading's own currency")
    func extraUsage() {
        #expect(Self.spend(Self.extra(150)) == "Extra usage £12.40 of £150.00 this month")
        #expect(Self.spend(Self.extra(150), Self.credits) == "Extra usage £12.40 of £150.00 this month")
        #expect(Self.spend(Self.extra(150, currency: nil)) == "Extra usage $12.40 of $150.00 this month")
    }

    @Test("Credits come next, with their value in dollars when it is known")
    func prepaid() {
        #expect(Self.spend(nil, Self.credits) == "796 credits ($31.84)")
        #expect(Self.spend(nil, .init(count: 796, dollars: nil)) == "796 credits")
        #expect(Self.spend(Self.extra(150, isEnabled: false), Self.credits) == "796 credits ($31.84)")
        #expect(Self.spend(Self.extra(nil), Self.credits) == "796 credits ($31.84)")
    }

    @Test("With neither, there is no extra usage")
    func neither() {
        #expect(Self.spend() == "No extra usage")
        #expect(Self.spend(nil, .init(count: 0, dollars: 0)) == "No extra usage")
        #expect(Self.spend(Self.extra(nil)) == "No extra usage")
    }

    @Test("Money and the count are spelled for the person's locale")
    func locales() {
        #expect(Self.spend(Self.extra(150), nil, "en_GB") == "Extra usage £12.40 of £150.00 this month")
        #expect(Self.spend(nil, Self.credits, "en_GB") == "796 credits (US$31.84)")
        #expect(Self.spend(nil, .init(count: 12_345, dollars: nil), "en_US") == "12,345 credits")
        #expect(Self.spend(nil, .init(count: 12_345, dollars: nil), "de_DE") == "12.345 credits")
    }
}
