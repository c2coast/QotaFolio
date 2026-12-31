import Foundation

/// What a launch of agents is likely to take of each Claude account's limits, worked out from the person's own record
/// of work: the dollars of an agent like those of the launch, over what one point of the account has lately taken.
struct Projection {
    /// The groups that have the dollars of an agent, in the launch's order.
    let parts: [Part]
    /// The groups with fewer than five agents like theirs on record.
    let leftOut: [FanOut.Group]
    /// The points of its week that each part is likely to take, in the parts' order, on each account that has a price of
    /// its own for every part. An account that lacks one has no entry: the other parts alone would say too little, and
    /// another account's price says nothing of this one, whose plan may be many times larger or smaller.
    let points: [AccountID: [Double]]
    private let prices: [AccountID: PointPrices]

    struct Part {
        let group: FanOut.Group
        let agent: AgentAverage
    }

    /// The higher figure over the likely one, chosen on one person's record, where few launches took more. It is a wide
    /// guess and no bound. `FitText` says the number in words.
    static let higher = 3.0

    /// `claude` is every Claude account, the hidden ones too.
    init(of launch: FanOut, for claude: [Account], from record: WorkRecord) {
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
        prices = PointPrices.of(claude, in: record, families: families)
        points = parts.isEmpty ? [:] : prices.compactMapValues { prices in
            let points = parts.compactMap { part in
                prices.price(of: part.group.family).map { Double(part.group.count) * part.agent.dollars / $0 }
            }
            return points.count == parts.count ? points : nil
        }
    }

    /// The percent of a limit that the launch is likely to take on the account. None on an account that has no figure,
    /// when no group that counts there has one, and for a session whose points have no known measure yet.
    func takes(of limit: Limit.Kind, on account: AccountID) -> Double? {
        guard let points = points[account] else { return nil }
        if limit == .session { return prices[account]?.session.map { $0 * points.reduce(0, +) } }
        guard limit.isModelWeek else { return points.reduce(0, +) }
        let counted = zip(parts, points).filter { $0.0.group.family.isCounted(by: limit) }
        return counted.isEmpty ? nil : counted.reduce(0) { $0 + $1.1 } / modelShareOfWeek
    }

    /// The families of the parts that none of the accounts has a price for.
    func unpriced(on accounts: [AccountID]) -> [FanOut.Family] {
        FanOut.Family.allCases.filter { family in
            parts.contains { $0.group.family == family } && accounts.allSatisfy { prices[$0]?.price(of: family) == nil }
        }
    }
}

extension FanOut.Family {
    /// Whether the limit is this model's own week.
    func isCounted(by limit: Limit.Kind) -> Bool {
        limit.isModelWeek && limit.name?.lowercased() == rawValue
    }
}
