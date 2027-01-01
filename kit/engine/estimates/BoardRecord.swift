import Foundation

/// What a person's own record hands to the drawing board, in the shape of `board/SHAPES.md`, section 7: what each of his ended
/// agents was made of, from which `board/rates.mjs` learns his rates, what one percent of each Claude account's week buys on each
/// model, and how the account of the asking session stands. It is numbers, the names of his agent types and those of his accounts.
public struct BoardRecord: Encodable, Sendable, Equatable {
    var agents: [Agent]
    /// The Claude accounts the person sees, the session's own first.
    var week: [Week]
    /// Until when the provider counts use by half, when it does now.
    var halfUntil: String?
    /// The account the session runs on. Nil when nobody knows it, when the person hid it, and when its week was never read.
    var account: Standing?

    /// - `accounts`: the ones the person sees. Work on `hidden` ones teaches too.
    /// - `readings`: each account's, for what is left now. The record's own are for what a percent has lately bought.
    public init(
        runs: [Run], work: WorkRecord, accounts: [Account], hidden: [Account], readings: [[SentReading]], sessionWeek: SessionWeek?, now: Date
    ) {
        agents = AgentTurns.all(runs).compactMap(Agent.init).sorted { ($0.ended, $0.start) < ($1.ended, $1.start) }
        halfUntil = CountedShare.halfUntil(at: now.timeIntervalSince1970).map { Date(timeIntervalSince1970: $0).formatted(.iso8601) }

        let newest = readings.compactMap { $0.last { $0.at <= now }?.reading }
        let session = sessionWeek.flatMap { SessionAccounts.account(on: $0, among: accounts + hidden, newest: newest) }
        let claude = accounts.filter { $0.provider == .anthropic }
        let prices = PointPrices.of(
            (accounts + hidden).filter { $0.provider == .anthropic }, in: work, families: ModelFamilies(work), now: now)
        week = (claude.filter { $0 == session } + claude.filter { $0 != session }).map { Week(of: $0.name, prices[$0.id]) }
        account = claude.first { $0 == session }.flatMap { account in
            newest.first { $0.account == account.id }.flatMap { Standing(account.name, $0, perWeek: prices[account.id]?.session, now: now) }
        }
    }

    /// As the board reads it. What is nil is left out.
    public var json: String {
        get throws { String(decoding: try JSONEncoder().encode(self), as: UTF8.self) }
    }

    /// One agent from its launch to its answer. The head of `board/rates.mjs` says what each number is for.
    struct Agent: Encodable, Equatable {
        var model, effort, type: String
        var ended: Double
        var requests, steps, start, last: Int
        /// The share of `start` that was read from the cache and not written.
        var cached: Double
        var written5m, written1h, output, lastOutput, brief: Int

        /// Nil for an agent that teaches no rate: a pane, which is a person's session too, one that did not end with an answer, one
        /// of which a part was not heard, one that changed its model or was compacted on the way, and one whose plugin did not say
        /// its steps yet.
        init?(_ agent: AgentTurns) {
            guard !agent.isPane, let first = agent.launch.first, let last = agent.launch.last,
                  first.opened == .launch, last.outcome == .answer, last.last >= first.first, first.first > 0,
                  agent.launch.allSatisfy({ $0.whole && $0.model == first.model && $0.effort == first.effort }),
                  first.model.hasPrefix("claude-"), let effort = first.effort, let brief = first.briefChars,
                  let firstRead = first.firstRead, let lastOutput = last.lastOutput else { return nil }
            let steps = agent.launch.compactMap(\.steps)
            guard steps.count == agent.launch.count else { return nil }
            func sum(_ value: (Run) -> Int) -> Int { agent.launch.reduce(0) { $0 + value($1) } }
            (model, self.effort, type) = (ModelName(first.model).short, effort, first.type ?? "general-purpose")
            (ended, requests, self.steps) = (last.endedAt.timeIntervalSince1970, sum(\.requests), steps.reduce(0, +))
            (start, self.last, cached) = (first.first, last.last, Double(firstRead) / Double(first.first))
            (written5m, written1h, output) = (sum(\.tokens.written5m), sum(\.tokens.written1h), sum(\.tokens.output))
            (self.lastOutput, self.brief) = (lastOutput, brief)
        }
    }

    /// What one percent of an account's week buys on each model, in units of work. Nil where too little is on record to say.
    struct Week: Encodable, Equatable {
        var of: String
        var fable, opus, sonnet, haiku: Double?

        init(of name: String, _ prices: PointPrices?) {
            of = name
            func price(_ family: FanOut.Family) -> Double? { prices?.price(of: family) }
            (fable, opus, sonnet, haiku) = (price(.fable), price(.opus), price(.sonnet), price(.haiku))
        }
    }

    /// What an account has left, in percent, with each moment in milliseconds.
    struct Standing: Encodable, Equatable {
        var name: String
        var now: Int
        var session: Window?
        var week: Window
        var own: OwnLimit?

        struct Window: Encodable, Equatable {
            var left: Double
            var resets: Int
            /// How many points of it go with one point of the week.
            var perWeek: Double?
        }

        struct OwnLimit: Encodable, Equatable {
            var model: String
            var left, perWeek: Double
        }

        init?(_ name: String, _ reading: Reading, perWeek: Double?, now: Date) {
            func milliseconds(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }
            /// A limit whose reset has passed since it was read is whole again. Its next time begins with this work, as that of one
            /// with no reset does.
            func window(_ limit: Limit, lasting seconds: Double) -> Window {
                if let resets = limit.resets?.instant, resets > now { return Window(left: 100 - limit.used.value, resets: milliseconds(resets)) }
                return Window(left: limit.resets == nil ? 100 - limit.used.value : 100, resets: milliseconds(now.addingTimeInterval(seconds)))
            }
            guard let week = reading.limit(.week).map({ window($0, lasting: secondsPerWeek) }) else { return nil }
            (self.name, self.now, self.week) = (name, milliseconds(now), week)
            session = reading.limit(.session).map { window($0, lasting: 5 * secondsPerHour) }
            session?.perWeek = perWeek
            own = reading.limits.first { $0.kind.isModelWeek }.flatMap { limit in
                limit.kind.name.map { OwnLimit(model: $0.lowercased(), left: window(limit, lasting: secondsPerWeek).left, perWeek: 1 / modelShareOfWeek) }
            }
        }
    }
}
