/// An agent's turns on record, cut into the pieces of its work: its launch, which is every turn before the first that a message
/// opened, so a turn that the notice of its own agent opened is in it, and then what each message asked. A pane is one piece,
/// with all its turns. It says of any agent what its pieces are, whether it has ended or still runs.
struct AgentTurns: Sendable {
    let id: String
    let first: Run
    /// Empty when the record starts after the launch did.
    let launch: ArraySlice<Run>
    let messages: [ArraySlice<Run>]

    var isPane: Bool { first.kind == .pane }

    private init(_ id: String, _ turns: [Run]) {
        (self.id, first) = (id, turns[0])
        let asked = turns[0].kind == .pane ? [] : turns.indices.filter { turns[$0].opened == .message }
        launch = turns[..<(asked.first ?? turns.endIndex)]
        messages = zip(asked, asked.dropFirst() + [turns.endIndex]).map { turns[$0..<$1] }
    }

    /// Every agent of a record, and no main loop.
    static func all(_ runs: [Run]) -> [AgentTurns] {
        let kinds: [Run.Kind] = [.subagent, .workflow, .teammate, .pane]
        return Dictionary(grouping: runs.filter { kinds.contains($0.kind) }, by: \.agent).map { id, turns in
            AgentTurns(id, turns.sorted { ($0.startedAt, $0.turn) < ($1.startedAt, $1.turn) })
        }
    }
}
