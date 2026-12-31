import Foundation

/// What a usual agent stands on, in words: a mean of so many, or for an effort with few on record a sentence that says what the figure
/// leans on. And the one stretch of work that much of it came from.
struct UsualAgentWords {
    private typealias Numbers = EstimateNumbers

    /// Whether the words go on from a figure, "the mean of the latest 10.", or are a sentence.
    let isMean: Bool
    private let words: String

    /// "about 0.16%: the mean of the latest 10.", "about 0.05%. You have run none at low, so ..."
    func after(_ figure: String) -> String { figure + (isMean ? ": " : ". ") + words }

    /// "That usual agent is the mean of the latest 10.", with no figure.
    func alone(_ noun: String) -> String { isMean ? "That usual \(noun) is \(words)" : words }

    /// - `type` and `minutes`: as the line names them.
    init(_ usual: UsualAgent, _ family: FanOut.Family, _ effort: FanOut.Effort, type: String?, minutes: Int?, noun: String, oneStretch: Ladder.OneStretch?) {
        let on = usual.stands, long = minutes.map { " that ran \(FitText.minutes(Double($0) / 2)) or more" } ?? ""
        var ofType = ""
        if let of = on.ofType, let type = type.map({ Takeoff.printed($0, most: 40) }) {
            // The figure leans on the type, so it is not the plain mean of them all, and the sentence says so.
            ofType = of.count == 0 ? ", none of them of type \(type)" : ", leaning to \(of.isAmongOwn ? "the \(of.count) of them" : "your latest \(of.count)") of type \(type)"
        }
        // With ten at no effort and every one at this effort, what it leans on is themselves.
        let isAll = on.leansOn == .everyEffort(count: on.own)
        if let lean = on.leansOn, !isAll {
            let run = "You have \(noun == "message" ? "sent" : "run") \(on.own == 0 ? "none" : "\(on.own)") at \(effort.rawValue)\(long)\(on.own == 0 ? "" : ofType), so this leans on your "
            isMean = false
            words = switch lean {
            case .effort(let near, let count, let steps):
                "\(run)\(Self.latest(count)) at \(near.rawValue), moved by \(steps == 1 ? "a usual step" : "\(steps) usual steps") between efforts."
            case .everyEffort(let count):
                "\(run)\(Self.latest(count)) \(noun == "message" ? "such" : family.name) \(noun)s at every effort."
            }
            return
        }
        let took = usual.minutes.map(Numbers.minutes) ?? ""
        let brief = usual.briefChars.map { " on a brief of \(Numbers.characters($0)) characters" } ?? ""
        let shape = (usual.isShapeTheirs ? usual.shape : nil).map { ", with \(Numbers.many(Whole.points($0.requests), "request")) in \(took)\(brief)" } ?? ", which ran \(took)"
        isMean = true
        // Beside the latest of a type that are not all among them, "those" could be either.
        let those = on.ofType.map { !$0.isAmongOwn } ?? false ? "the latest \(on.own) of every type" : "those \(on.own)"
        words = "the mean of the \(isAll ? "\(on.own) on record" : "latest \(on.own)")\(long)\(ofType)\(shape)."
            + (oneStretch.map { " \($0.agents) of \(those) came from one stretch of work, so the figure leans on it." } ?? "")
    }

    /// "latest 50" where there may be more, and else "12".
    static func latest(_ count: Int) -> String { count == UsualAgent.most ? "latest \(count)" : "\(count)" }
}
