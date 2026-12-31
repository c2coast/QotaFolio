import Foundation

/// How an estimate says its numbers. A percent is as fine as the reader can use: tenths while small, and whole from 3 on.
enum EstimateNumbers {
    static func isUnderTenth(_ percent: Double) -> Bool { percent < 0.05 }

    /// "under 0.1%", "1.4%", "2%", "12%".
    static func percent(_ value: Double) -> String { isUnderTenth(value) ? "under 0.1%" : bare(value) + "%" }

    /// "0.7 to 2.8%". A range whose ends print alike is printed once.
    static func range(_ range: ClosedRange<Double>) -> String {
        let (low, high) = (range.lowerBound, range.upperBound)
        if percent(low) == percent(high) { return percent(high) }
        return (isUnderTenth(low) ? "under 0.1" : bare(low)) + " to " + percent(high)
    }

    private static func bare(_ value: Double) -> String {
        value < 2.95 ? tenths(value) : "\(Whole.points(value))"
    }

    /// The price of one, in two figures, because a reader multiplies it: "about 0.16%", "about 0.013%", "under 0.01%".
    static func one(_ value: Double) -> String {
        guard value >= 0.005 else { return "under 0.01%" }
        return "about " + twoFigures(value) + "%"
    }

    private static func twoFigures(_ value: Double) -> String {
        guard value < 9.95 else { return "\(Whole.points(value))" }
        let places = max(0, 1 - Int(log10(value).rounded(.down)))
        let said = String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
        return said.contains(".") ? said.replacing(/\.?0+$/, with: "") : said
    }

    /// "1.4", "2", "0.3".
    static func tenths(_ value: Double) -> String {
        let tenths = Whole.points(value * 10)
        return tenths % 10 == 0 ? "\(tenths / 10)" : "\(tenths / 10).\(tenths % 10)"
    }

    /// "0.85", "1.40".
    static func hundredths(_ value: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value) }

    /// "200 thousand tokens".
    static func tokens(_ value: Double) -> String {
        value < 1000 ? "under a thousand tokens" : "\(Whole.points(value / 1000)) thousand tokens"
    }

    /// "4,000": to the hundred from a thousand on.
    static func characters(_ value: Double) -> String {
        let whole = value < 1000 ? Whole.points(value) : Whole.points(value / 100) * 100
        return whole.formatted(.number.locale(Locale(identifier: "en_US")))
    }

    /// "about 6 minutes", "about a minute", "under a minute".
    static func minutes(_ value: Double) -> String {
        switch value {
        case ..<0.5: "under a minute"
        case ..<1.5: "about a minute"
        default: "about \(Whole.points(value)) minutes"
        }
    }

    /// "one agent", "two agents", "three agents": fewer than four, and a middle between two of them is the higher.
    static func few(_ agents: Double) -> String {
        switch Whole.points(agents) {
        case ...1: "one agent"
        case 2: "two agents"
        case 3: "three agents"
        default: "four agents or more"
        }
    }

    /// "20 requests", "1 agent".
    static func many(_ count: Int, _ one: String) -> String { "\(count) \(one)\(count == 1 ? "" : "s")" }
}
