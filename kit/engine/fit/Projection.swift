import Foundation

/// What a launch of agents is likely to take of each Claude account's limits, worked out from the person's own record
/// of work: the dollars of an agent like those of the launch, over what one point of the account has lately taken.
struct Projection {
    /// The groups that have the dollars of an agent, in the launch's order.
    let parts: [Part]
    /// The groups with fewer than five agents like theirs on record.
    let leftOut: [FanOut.Group]
    /// What the parts are likely to take, in their order, on each account that has a price of its own for every part.
    let taken: [AccountID: PointsTaken]
    private let prices: [AccountID: PointPrices]

    struct Part {
        let group: FanOut.Group
        let agent: AgentAverage
    }

    /// The higher figure over the likely one, chosen on one person's record, where few launches took more. It is a wide
    /// guess and no bound. `FitText` says the number in words.
    static let higher = 3.0

    /// `claude` is every Claude account, the hidden ones too. `now` is when the launch is asked about.
    init(of launch: FanOut, for claude: [Account], from record: WorkRecord, now: Date) {
        let families = ModelFamilies(record)
        var parts: [Part] = [], leftOut: [FanOut.Group] = []
        for group in launch.groups {
            if let agent = AgentAverage(of: group, in: record.runs, families: families) {
                parts.append(Part(group: group, agent: agent))
            } else {
                leftOut.append(group)
            }
        }
        (self.parts, self.leftOut) = (parts, leftOut)
        prices = PointPrices.of(claude, in: record, families: families, now: now)
        let work = parts.map { (family: $0.group.family, dollars: Double($0.group.count) * $0.agent.dollars) }
        taken = parts.isEmpty ? [:] : prices.compactMapValues { PointsTaken(by: work, at: $0) }
    }

    /// The families of the parts that none of the accounts has a price for.
    func unpriced(on accounts: [AccountID]) -> [FanOut.Family] {
        FanOut.Family.allCases.filter { family in
            parts.contains { $0.group.family == family } && accounts.allSatisfy { prices[$0]?.price(of: family) == nil }
        }
    }
}
