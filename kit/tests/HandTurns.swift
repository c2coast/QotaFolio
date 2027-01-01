import Foundation
import Kit

/// Turns written by hand as the mod says them in a post's `work`, and the runs they are to become. The clock is
/// `RoomSpentTests`', in seconds from 14:00:00 UTC on 10 December 2026.
enum HandTurn {
    /// An entry of `work` of the conversation c1. `more` is any other field of it, as JSON writes it.
    static func said(
        _ turn: String, _ agent: String, _ kind: String, opened: String, parent: String? = "main", model: String = "claude-opus-5-6", from start: Int, to end: Int,
        outcome: String? = nil, requests: Int, context: (Int, Int), tokens: [Int], _ more: String = ""
    ) -> String {
        #"{"turn": "\#(turn)", "agent": "\#(agent)", "conversation": "c1", "parent": \#(Hand.q(parent)), "kind": "\#(kind)", "opened": "\#(opened)", "#
            + #""whole": true, "model": "\#(model)", "effort": "high", "startedAt": \#(Hand.at(start)), "endedAt": \#(Hand.at(end)), "#
            + #""outcome": \#(Hand.q(outcome)), "requests": \#(requests), "first": \#(context.0), "last": \#(context.1), "input": \#(tokens[0]), "#
            + #""written5m": \#(tokens[1]), "written1h": \#(tokens[2]), "read": \#(tokens[3]), "output": \#(tokens[4])\#(more)}"#
    }

    static func run(
        _ turn: String, _ agent: String, _ kind: Run.Kind, opened: Run.Opened, parent: String? = "c1", type: String? = nil, from start: Int, to end: Int,
        outcome: Run.Outcome? = nil, requests: Int, context: (Int, Int), tokens: [Int], steps: Int? = nil, firstRead: Int? = nil,
        lastOutput: Int? = nil, answerChars: Int? = nil, briefChars: Int? = nil
    ) -> Run {
        Run(turn: turn, agent: agent, conversation: "c1", parent: parent, kind: kind, type: type, workflow: nil, background: nil, opened: opened, whole: true,
            model: "claude-opus-5-6", effort: "high", startedAt: RoomSpentTests.date(start), endedAt: RoomSpentTests.date(end), outcome: outcome,
            requests: requests, first: context.0, last: context.1,
            tokens: Run.Tokens(input: tokens[0], written5m: tokens[1], written1h: tokens[2], read: tokens[3], output: tokens[4]),
            steps: steps, firstRead: firstRead, lastOutput: lastOutput, answerChars: answerChars, parentAtStart: nil, parentAtEnd: nil, briefChars: briefChars)
    }
}
