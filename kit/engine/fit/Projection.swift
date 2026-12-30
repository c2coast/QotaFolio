import Foundation

/// What a launch of agents is likely to take of each Claude account's limits, worked out from the person's own record
/// of work: the dollars of an agent like those of the launch, over what one point of the account has lately taken.
struct Projection {
    /// The groups that have a figure, in the launch's order.
    let parts: [Part]
    /// The groups that have none yet, and why.
    let leftOut: [(group: FanOut.Group, why: Missing)]
    private let prices: [AccountID: PointPrices]
    /// The dearest price of each family among the accounts, the fewest dollars for a point.
    private let dearest: [FanOut.Family: Double]

    struct Part {
        let group: FanOut.Group
        let agent: AgentAverage
    }

    enum Missing {
        /// Fewer than five agents like the group's are on record.
        case agents
        /// No account has a price for the family.
        case price
    }

    /// The higher figure over the likely one, chosen on one person's record, where few launches took more. It is a wide
    /// guess and no bound. `FitText` says the number in words.
    static let higher = 3.0

    /// `claude` is every Claude account, the hidden ones too.
    init(of launch: FanOut, for claude: [Account], from record: WorkRecord) {
        let families = ModelFamilies(record)
        let prices = PointPrices.of(claude, in: record, families: families)
        var dearest: [FanOut.Family: Double] = [:], parts: [Part] = [], leftOut: [(FanOut.Group, Missing)] = []
        for group in launch.groups {
            dearest[group.family] = prices.values.compactMap { $0.price(of: group.family) }.min()
            if let agent = AgentAverage(of: group, in: record.runs, families: families) {
                if dearest[group.family] == nil { leftOut.append((group, .price)) } else { parts.append(Part(group: group, agent: agent)) }
            } else {
                leftOut.append((group, .agents))
            }
        }
        (self.prices, self.dearest, self.parts, self.leftOut) = (prices, dearest, parts, leftOut)
    }

    /// The points of the account's week that a part is likely to take.
    func points(_ part: Part, on account: AccountID) -> Double {
        let price = prices[account]?.price(of: part.group.family) ?? dearest[part.group.family]!
        return Double(part.group.count) * part.agent.dollars / price
    }

    /// The percent of a limit that the launch is likely to take on the account. None when no group that counts there
    /// has a figure, and for a session whose points have no known measure yet.
    func takes(of limit: Limit.Kind, on account: AccountID) -> Double? {
        func sum(_ parts: [Part]) -> Double? {
            parts.isEmpty ? nil : parts.reduce(0) { $0 + points($1, on: account) }
        }
        if limit == .session {
            return prices[account]?.session.flatMap { session in sum(parts).map { $0 * session } }
        }
        guard limit.isModelWeek else { return sum(parts) }
        return sum(parts.filter { $0.group.family.isCounted(by: limit) }).map { $0 / modelShareOfWeek }
    }

    /// The parts whose price is another account's, because this one has none.
    func borrowed(on account: AccountID) -> [Part] {
        parts.filter { prices[account]?.price(of: $0.group.family) == nil }
    }

    /// Whether the account has a price of its own for any model.
    func hasPrice(_ account: AccountID) -> Bool {
        prices[account].map { $0.own.price != nil || $0.others.price != nil } ?? false
    }

    /// The parts whose price on the account is that of other work there, because the account's record holds too little of
    /// their own to tell the two apart. The other work is Opus's for Sonnet, and Sonnet's for any other.
    func sharing(on account: AccountID) -> [Part] {
        parts.filter { part in
            guard let (window, column) = prices[account]?.place(of: part.group.family), case .shared(_, fewer: column) = window.price else { return false }
            return true
        }
    }

    /// When the account began to count work at a new rate, when a figure stands on under five points since. The later
    /// moment, when both of its prices began again.
    func newRate(on account: AccountID) -> Date? {
        let windows = parts.compactMap { prices[account]?.place(of: $0.group.family).window }
        return windows.filter { !Meters.holds($0.points, 5) }.compactMap(\.step).max().map(Date.init(timeIntervalSince1970:))
    }
}

extension FanOut.Family {
    /// Whether the limit is this model's own week.
    func isCounted(by limit: Limit.Kind) -> Bool {
        limit.isModelWeek && limit.name?.lowercased() == rawValue
    }
}
