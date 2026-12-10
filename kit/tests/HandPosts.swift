import Foundation
import Kit

/// Posts written by hand as the mod sends them, for the cards' rules. One session, `hand`, posts from process 7;
/// its main loop launched every agent whose parent is `main`. The clock starts at 14:00:00 UTC on 10 December
/// 2026, and the cards are read a minute later.
enum Hand {
    static let t0: Int64 = 1_796_911_200_000
    static func at(_ second: Int) -> Int64 { t0 + Int64(second) * 1000 }

    /// A string as JSON writes it.
    static func q(_ text: String) -> String { String(decoding: try! JSONEncoder().encode(text), as: UTF8.self) }
    static func q(_ text: String?) -> String { text.map(q) ?? "null" }

    /// One agent's statement. `doing` is the inside of its `doing` after the phase, such as `"tool": {...}`.
    static func agent(
        _ id: String, parent: String = "main", name: String? = nil, description: String? = "worker", type: String? = "general-purpose",
        model: String? = "claude-sonnet-5-5", effort: String? = "low", tokens: Int? = 10_000, window: Int? = 1_000_000,
        status: String = "running", phase: String = "thinking", doing: String = "", failure: String? = nil, started: Int = 1,
        lines: [String] = []
    ) -> String {
        let context = tokens.map { #"{"tokens": \#($0), "window": \#(window.map(String.init) ?? "null")}"# } ?? "null"
        let ended = ["finished", "failed", "stopped"].contains(status) ? "\(at(started + 30))" : "null"
        return """
            {"id": "\(id)", "kind": "subagent", "parent": "\(parent)", "name": \(q(name)), "description": \(q(description)),
             "type": \(q(type)), "model": \(q(model)), "effort": \(q(effort)), "context": \(context), "status": "\(status)",
             "doing": {"phase": "\(phase)", "since": \(at(started))\(doing.isEmpty ? "" : ", " + doing)}, "startedAt": \(at(started)),
             "endedAt": \(ended), "failure": \(q(failure)), "answer": null, "lines": [\(lines.joined(separator: ","))]}
            """
    }

    static let main = """
        {"id": "main", "kind": "main", "model": "claude-opus-5-5", "effort": "high", "status": "running",
         "doing": {"phase": "waiting", "since": \(t0)}, "startedAt": \(t0)}
        """

    /// The cards after one post that holds the main loop and these agents.
    static func cards(_ agents: String...) -> [Card] { room(agents).cards(for: [7], at: at(60)).cards }

    static func room(_ agents: [String]) -> Room {
        let json = #"{"session": {"id": "hand", "name": "hand"}, "agents": [\#(([main] + agents).joined(separator: ","))]}"#
        var room = Room()
        _ = room.take(try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8)), from: 7, at: at(60))
        return room
    }

    /// The units of one agent whose lines and doing are these.
    static func units(_ lines: [String], phase: String = "thinking", doing: String = "", status: String = "running") -> [TranscriptUnit] {
        cards(agent("a1", status: status, phase: phase, doing: doing, lines: lines)).first?.transcript ?? []
    }

    static func said(_ text: String) -> String { #"{"t": \#(at(2)), "kind": "said", "text": \#(q(text))}"# }

    static func ran(_ tool: String, _ caption: String, _ result: String? = nil, ok: Bool = true) -> String {
        #"{"t": \#(at(2)), "kind": "ran", "tool": "\#(tool)", "text": \#(q(caption)), "result": \#(q(result)), "ok": \#(ok)}"#
    }

    static func launched(_ agent: String) -> String { #"{"t": \#(at(2)), "kind": "launched", "agent": "\#(agent)", "text": "x"}"# }

    static func ended(_ agent: String, _ status: String, _ text: String) -> String {
        #"{"t": \#(at(2)), "kind": "ended", "agent": "\#(agent)", "status": "\#(status)", "text": \#(q(text))}"#
    }

    static func message(from: String, _ text: String) -> String {
        #"{"t": \#(at(2)), "kind": "message", "from": "\#(from)", "text": \#(q(text))}"#
    }

    static func compacted(_ before: Int, _ after: Int) -> String {
        #"{"t": \#(at(2)), "kind": "compacted", "text": "context compacted", "before": \#(before), "after": \#(after)}"#
    }
}
