import Foundation

extension Room {
    /// The cards of the asker's room at `now`, in milliseconds since 1970: one card for each agent its main loop
    /// launched. `ancestors` are as `text(for:agent:width:at:zone:)` takes them: the room is the first seat's
    /// among them. No cards when no seat is among them.
    public func cards(for ancestors: [Int32], at now: Int64) -> Cards {
        room(for: ancestors, at: now).map(cards(of:)) ?? Cards(cards: [])
    }

    /// The cards of one room, as it prints.
    func cards(of block: Block) -> Cards {
        guard let lead = block.entries[block.root] else { return Cards(cards: []) }
        let top = block.kids(of: lead)
        let names = numbered(top.map(\.agent.cardName))
        return Cards(cards: zip(top, names).map { entry, name in
            let family = entry.family(in: block)
            return Card(
                key: entry.cardKey, name: name, label: entry.agent.label, context: entry.agent.shownContext,
                state: entry.state(in: block), transcript: entry.transcript(in: block, kids: family?.names ?? [:]),
                family: family?.family)
        })
    }
}

private extension Entry {
    var cardKey: String { "\(key.session)/\(key.agent)" }

    /// Working until it ends. Idle only when its turn ended and none of its own agents is at work.
    func state(in block: Block) -> State {
        switch agent.status {
        case .finished: .finished
        case .failed: .failed(reason: agent.failure.map(oneLine).flatMap { $0.isEmpty ? nil : $0 })
        case .stopped: .stopped
        case .idle where !block.kids(of: self).contains { !$0.agent.status.ended }: .idle
        case .running, .waiting, .idle, .unknown: .working
        }
    }

    /// The agent's family, and the short name of each of its agents by its ref. Nil when it launched none.
    func family(in block: Block) -> (family: Family, names: [AgentRef: String])? {
        let kids = block.kids(of: self)
        guard !kids.isEmpty else { return nil }
        let names = shortNames(kids.map(\.agent.cardName))
        let labels = kids.map(\.agent.label)
        let counts = labels.reduce(into: [Label: Int]()) { $0[$1, default: 0] += 1 }
        let most = counts.values.max() ?? 0
        let shared = labels.first { counts[$0] == most } ?? labels[0]
        var agents: [Member] = []
        for (kid, name) in zip(kids, names) {
            let state = kid.state(in: block)
            guard state != .finished else { continue }
            let theirs = kid.family(in: block)
            agents.append(Member(
                key: kid.cardKey, name: name, label: kid.agent.label == shared ? nil : kid.agent.label,
                context: kid.agent.shownContext, state: state,
                newest: kid.transcript(in: block, kids: theirs?.names ?? [:]).last, family: theirs?.family))
        }
        let family = Family(label: shared, agents: agents, finished: kids.count - agents.count)
        return (family, Dictionary(uniqueKeysWithValues: zip(kids.map(\.key), names)))
    }
}

private extension AgentSaid {
    /// What a card calls it: its title as plain text, else `agent`.
    var cardName: String { title.map(plain).flatMap { $0.isEmpty ? nil : $0 } ?? "agent" }

    var label: Label {
        Label(modelName?.family ?? "model unknown", effort.map(oneLine).flatMap { $0.isEmpty ? nil : $0 })
    }

    var shownContext: ContextLevel? { context?.percent.map(ContextLevel.init(shown:)) }
}
