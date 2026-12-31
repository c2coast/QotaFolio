import Foundation

/// The loop that asks the app a question about its own work: a session's main loop, a teammate in a pane of its own, or an agent of one of them.
public nonisolated struct AskingLoop: Sendable, Equatable {
    /// Claude Code's id of the loop, as the runs of what it launches say it: a main loop's conversation, or an agent's id.
    public let loop: String
    /// Its model, its effort and its context now. Nil while the Room has not heard all three.
    public let session: CallingSession?
    /// The week of the plan that its session runs on.
    public let week: SessionWeek

    public init(loop: String, session: CallingSession?, week: SessionWeek) { (self.loop, self.session, self.week) = (loop, session, week) }

    /// An agent that the session does not have.
    public struct Unknown: Error, Equatable, CustomStringConvertible {
        public let agent: String
        public init(agent: String) { self.agent = agent }

        public var description: String {
            "The request: agent is \"\(Takeoff.printed(agent, most: 40))\", and this session's list has no such agent. It is the id of the agent that launches the work, and is left out for the session's main loop."
        }
    }
}

extension Room {
    /// Who asks, by the caller's process and that process's ancestors, nearest first: the main loop of the first seat among them, or the agent of it with this id.
    /// Nil when none of them holds a seat, and when the plugin has not said the seat's conversation: what such a loop launches could not be found.
    ///
    /// A teammate in a pane of its own holds a seat, so it is the loop of its own conversation. A lead cannot ask for it: its row is under the id of its team, which is no loop's.
    public func asker(for ancestors: [Int32], agent: String?) throws(AskingLoop.Unknown) -> AskingLoop? {
        guard let seat = ancestors.lazy.compactMap({ self.seat(of: $0) }).first else { return nil }
        let id = agent ?? "main", row = seat.agents[id]
        if id != "main", row == nil || row?.kind == .pane { throw AskingLoop.Unknown(agent: id) }
        guard let conversation = seat.session.conversation else { return nil }
        let session = row.flatMap { row in
            row.model.flatMap { model in
                row.effort.flatMap(FanOut.Effort.init).flatMap { effort in row.context?.tokens.flatMap { CallingSession(model: model, effort: effort, context: $0) } }
            }
        }
        return AskingLoop(loop: id == "main" ? conversation : id, session: session, week: SessionWeek(seat.session.limits))
    }
}
