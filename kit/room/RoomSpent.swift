import Foundation

/// What one accepted post of a seat spent since the seat's accepted post before it: the rule the head of `Spent.swift`
/// names. A post says running totals, the conversation's `cost` and each agent's, and the seat holds the post before it
/// whole, so the rule reads the two, and keeps only the cost each agent last said, which outlives the agent's row.
///
/// - **The dollars.** Nothing is spent, and the post is the baseline the next one is read against, when the seat is new,
///   when either post says no conversation or no cost, when the conversation is another, or when its cost fell. That is
///   the first post of a process or of the app, a `/clear`, a `/resume`, which swaps in the resumed conversation's stored
///   total, and a copy of the mod that says costs taking over from one that did not. Otherwise the conversation's rise is
///   shared out: each agent the post names, but the main loop, gets the rise of its own cost under its model, and 0 when
///   its cost fell; the main loop gets what is left, under its own model. So the dollars of a post always add up to the
///   conversation's rise.
/// - **Where an agent's rise starts.** From the cost the seat last held for it. An agent no post of the conversation has
///   named yet starts from 0 when it started after the seat's memory began, because everything it cost is in the rises
///   the seat has seen. One that started before, at work while the app was not running or in a conversation a `/resume`
///   brought back, starts from the cost it first says, because its past is in no rise the seat has seen: its part of that
///   post falls to the main loop. An agent that says it was `resumed` started before whatever its start says: Claude Code
///   gives it a new one, with its whole past cost, and after the app restarted the seat holds no cost of it.
/// - **What is left may be below zero.** The mod reads the agents' costs a moment before the conversation's, so one post
///   can give an agent a rise that the conversation's total held a post earlier. The next post evens it out, so it is not
///   clamped.
/// - **An agent the post does not name gets nothing**, and any rise of it falls to the main loop. The seat keeps the cost
///   each agent last said in the conversation, also after its row leaves the Room ten minutes after its end, so an agent
///   resumed at any time is read against what it had spent. A new conversation starts that memory over, as Claude Code
///   starts every agent's cost over.
/// - **A teammate in a pane of its own** is a process with a seat and a conversation of its own, so its own posts say
///   what it spent. Its lead's row for it carries no cost, and gets nothing.
/// - **A part with no model** stays in what is left, and the main loop's part with no model is not kept. A part of less
///   than a billionth of a dollar either way is what subtracting two totals leaves, and is nothing.
/// - **The finished agents** are each agent the post says has ended, failed or stopped included, that the seat did not
///   hold as ended and that ended less than ten minutes before, with a cost above zero and a model, and with its end never
///   before its start, which the record holds. Claude Code can list an ended agent until the session ends, and the seat
///   lets its row go after ten minutes, so the age keeps such an agent from being finished at every post. An agent that is
///   resumed and ends again is finished again.
/// - **A workflow's agent** is in no row, because Claude Code does not list it, and only its turns in `work` say what it
///   did, in tokens. So each turn of one in the present conversation counts as an agent of its own whose cost is its
///   tokens at list price, by the rules above. Were a workflow's agent listed one day, its row would say its cost, and its
///   turns count for nothing here. A turn whose model has no list price stays with the main loop.
extension Seat {
    /// What an agent, or a turn of a workflow's agent, says it has cost from its start, and the id that is remembered by.
    private struct Cost {
        var id: String
        var model: String?
        var dollars: Double?
        var startedAt: Date
        var resumed = false
    }

    /// What `post`, which this seat has just taken and whose runs are `runs`, spent since the seat as it was, `before`,
    /// and the costs it says, kept for the next post. Nil when it spent nothing and says no run.
    mutating func spend(_ post: SessionPost, runs: [Run], since before: Seat?, at now: Int64) -> Spent? {
        let rows = post.agents.compactMap { agents[$0.id] }.filter { $0.id != "main" }
        let turns = runs.filter { $0.kind == .workflow && $0.conversation == session.conversation && agents[$0.agent] == nil }
        let said = rows.map { Cost(id: $0.id, model: $0.model, dollars: $0.cost, startedAt: Self.date($0.startedAt), resumed: $0.resumed == true) }
            + turns.map { Cost(id: $0.turn, model: $0.model, dollars: ListPrice(of: $0.model)?.dollars(for: $0.tokens), startedAt: $0.startedAt) }
        var spent = Spent(of: session, at: now, runs: runs)
        spent.finished = rows.compactMap { run($0, endedBefore: before?.agents[$0.id]?.status.ended ?? false, at: now) }
        spent.dollars = before.map { dollars(of: said, since: $0) } ?? [:]
        if session.conversation != before?.session.conversation { (costs, costsSince) = ([:], now) }
        for one in said { costs[one.id] = one.dollars ?? costs[one.id] ?? 0 }
        return spent.isEmpty ? nil : spent
    }

    /// The conversation's rise since `before`, by model.
    private func dollars(of said: [Cost], since before: Seat) -> [String: Double] {
        guard let conversation = session.conversation, conversation == before.session.conversation,
              let total = session.cost, let was = before.session.cost, total >= was else { return [:] }
        var parts: [String: Double] = [:]
        var left = total - was
        for one in said {
            guard let model = one.model, let cost = one.dollars,
                  let was = before.costs[one.id] ?? (!one.resumed && one.startedAt >= Self.date(before.costsSince) ? 0 : nil) else { continue }
            let part = max(0, cost - was)
            parts[model, default: 0] += part
            left -= part
        }
        if let model = agents["main"]?.model { parts[model, default: 0] += left }
        return parts.filter { abs($0.value) >= 1e-9 }
    }

    /// The agent's run, when this post first says that it ended.
    private func run(_ row: AgentSaid, endedBefore: Bool, at now: Int64) -> AgentRun? {
        guard row.status.ended, !endedBefore, !row.gone(at: now), let cost = row.cost, cost > 0, let model = row.model else { return nil }
        let end = max(row.endedAt ?? now, row.startedAt)
        return AgentRun(agent: row.id, model: model, effort: row.effort, startedAt: Self.date(row.startedAt), endedAt: Self.date(end), dollars: cost)
    }

    static func date(_ milliseconds: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000) }
}

extension Spent {
    /// The runs that a post of this session says, with its week, and nothing spent.
    init(of session: SessionSaid, at now: Int64, runs: [Run]) {
        let week: ResetTime? = if case .resets(let time) = SessionWeek(session.limits) { time } else { nil }
        self.init(at: Seat.date(now), week: week, dollars: [:], finished: [], runs: runs)
    }
}
