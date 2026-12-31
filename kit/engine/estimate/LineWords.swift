import Foundation

/// How a text calls a line of a layout, and who works in it.
extension Takeoff.Line {
    /// "builders, 7 Opus agents at high, each builds one story from its ticket". A head-count's line has no id worth saying.
    var headline: String {
        guard let does else { return label }
        return label + ", " + (agents.map { $0.count.highest == 1 ? "" : "each " } ?? "") + EstimateText.inSentence(Takeoff.printed(does))
    }

    /// "builders, 7 Opus agents at high": the same without what they do.
    var label: String {
        switch work {
        case .agents(let agents):
            let who = agents.who + (agents.minutes.map { ", " + FitText.minutes(Double($0)) + (agents.count.highest == 1 ? "" : " each") } ?? "")
            return does == nil ? who : id.said + ", " + who
        case .session: return id.said + ", this session"
        case .added: return id == .handling ? "This session's own turns, from the launch to the last report" : "What these agents are asked after their first report"
        }
    }
}

extension Takeoff.Agents {
    /// "7 Opus agents at high", "3 to 14 Sonnet agents at low", "0 to 2 messages to builders".
    var who: String { Self.who(count.lowest, count.highest, model, effort, kind, messagesTo: again?.said) }

    /// - `messagesTo`: how the line is called that messages go back to.
    static func who(_ lowest: Int, _ highest: Int, _ model: FanOut.Family?, _ effort: FanOut.Effort?, _ kind: Takeoff.Kind, messagesTo again: String?) -> String {
        let s = highest == 1 ? "" : "s", count = lowest == highest ? "\(lowest)" : "\(lowest) to \(highest)"
        if let again { return "\(count) message\(s) to \(again)" }
        let noun = (kind == .pane ? "pane" : "agent") + s
        return "\(count) \(model.map { "\($0.name) \(noun)" } ?? "\(noun) on this session's model") at \(effort?.rawValue ?? "this session's effort")"
    }
}

extension Takeoff.Quantity {
    /// "7", "3 to 14".
    var said: String { lowest == highest ? "\(lowest)" : "\(lowest) to \(highest)" }
}
