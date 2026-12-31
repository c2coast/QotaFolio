import Foundation

/// What is left of a limit now, and whether work fits in it: the one judgement that a projection of a launch and an
/// estimate of a body of work both print.
struct LimitLeft {
    /// "91% is left until Fri 13:00", or "100% is left since it reset Fri 13:00".
    let said: String
    private let used: Double
    /// Whether waiting for the reset gives back what is used.
    private let comesBack: Bool

    init(_ limit: Limit, _ words: TimeWords) {
        let reset = limit.resets.map { words.now >= $0.instant } ?? false
        used = reset ? 0 : limit.used.value
        said = "\(Whole.left(used))% is left" + (limit.resets.map { (reset ? " since it reset " : " until ") + words.day($0.instant) } ?? "")
        comesBack = limit.resets != nil && !reset
    }

    /// Whether work takes more than a third of what is left.
    func isPastAThird(_ percent: Double) -> Bool { percent * 3 > 100 - used }

    /// "fits" when the higher figure does, "likely fits" when the likely one does, and else that it does not.
    func verdict(likely: Double, higher: Double) -> String {
        if used + higher <= 100 { return "fits" }
        if used + likely <= 100 { return "likely fits" }
        // Work that takes more than the whole limit does not fit after the reset either.
        return comesBack && likely <= 100 ? "does not fit before then" : "does not fit"
    }
}
