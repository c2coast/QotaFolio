import Foundation

/// What one agent of a group costs: the average of this person's own latest agents like it. The average, and not the
/// middle one, because a launch takes the sum of its agents, and a few dear ones carry much of it.
///
/// Agents are alike by family and effort. The version is left out: it says little of the cost, and a new version would
/// start with no agents. When the group names a length, only agents that ran at least half as long count, because a
/// long agent costs several times a usual one. An hour of an agent has no price of its own: a long agent waits on
/// builds and on its own agents.
struct AgentAverage {
    /// The mean, in dollars.
    let dollars: Double
    /// How many agents it stands on: 5 to 50.
    let agents: Int
    /// How long they ran, the middle one.
    let minutes: Double
    /// Whether they are of the family at any effort, because fewer than five at the group's own are on record.
    let anyEffort: Bool

    /// The fewest agents an average stands on, and the most: the latest by their end.
    static let fewest = 5, most = 50

    /// None when fewer than five agents of the family are on record.
    init?(of group: FanOut.Group, in runs: [AgentRun], families: ModelFamilies) {
        let alike = runs.filter { run in
            families[run.model] == group.family.rawValue
                && run.endedAt.timeIntervalSince(run.startedAt) >= group.shortest * 60
        }
        let own = alike.filter { $0.effort == group.effort.rawValue }
        anyEffort = own.count < Self.fewest
        let stands = (anyEffort ? alike : own).suffix(Self.most)
        guard stands.count >= Self.fewest else { return nil }
        agents = stands.count
        dollars = stands.reduce(0) { $0 + $1.dollars } / Double(stands.count)
        let lengths = stands.map { $0.endedAt.timeIntervalSince($0.startedAt) / 60 }.sorted()
        minutes = (lengths[(lengths.count - 1) / 2] + lengths[lengths.count / 2]) / 2
    }
}

extension FanOut.Group {
    /// The shortest run that the group is judged by, in minutes: half the length it names, or any.
    var shortest: Double { Double(minutes ?? 0) / 2 }
}

/// The family of each Claude model in a record, such as `opus`, each id read once. A model of anybody else has none,
/// whatever its name holds, so a local model's rows change nothing.
struct ModelFamilies {
    private let families: [String: String]

    init(_ record: WorkRecord) {
        let ids = Set(record.spend.map(\.model)).union(record.runs.map(\.model)).filter { $0.hasPrefix("claude-") }
        families = Dictionary(uniqueKeysWithValues: ids.map { ($0, ModelName($0).family) })
    }

    subscript(_ model: String) -> String? { families[model] }
}
