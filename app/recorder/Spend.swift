import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// Keeps what one post of a seat spent, in one transaction.
    ///
    /// Each part of `dollars` is added to the row of its minute, week and model, so every write is an
    /// addition and two writes in either order leave the same rows. The minute is the whole minutes since
    /// 1970 of `at`, and the week is the session's reset in whole seconds. A `Spent` with no week keeps
    /// no dollars: its session never said which week it spends from. A part below zero is kept as it is,
    /// because the next post evens it out.
    ///
    /// Each finished agent is kept under its id, and a later write of the same agent never lowers its cost
    /// and never moves its end earlier: the larger cost stays, and the later end with its model and effort.
    /// The start stays the earliest. An agent whose cost is not above zero is left out, as a part that is
    /// not a number is.
    public func add(_ spent: Spent) async throws {
        guard !spent.isEmpty else { return }
        try await db.write { db in
            if let week = spent.week {
                let minute = Int64((spent.at.timeIntervalSince1970 / 60).rounded(.down))
                let reset = Int64(week.instant.timeIntervalSince1970.rounded())
                for (model, usd) in spent.dollars.sorted(by: { $0.key < $1.key }) where usd.isFinite {
                    try db.execute(sql: """
                        INSERT INTO spend (minute, week, model, usd) VALUES (?, ?, ?, ?)
                        ON CONFLICT (minute, week, model) DO UPDATE SET usd = usd + excluded.usd
                        """, arguments: [minute, reset, model, usd])
                }
            }
            for run in spent.finished where run.dollars > 0 && run.dollars.isFinite {
                let start = run.startedAt.timeIntervalSince1970
                let end = max(run.endedAt.timeIntervalSince1970, start)
                // The row whose end is later, ties by model and then effort, says the model and the effort.
                // Every column on the right of an assignment is the row as it was before it.
                try db.execute(sql: """
                    INSERT INTO agentRun (agent, model, effort, startedAt, endedAt, usd) VALUES (?, ?, ?, ?, ?, ?)
                    ON CONFLICT (agent) DO UPDATE SET
                      model = CASE WHEN (excluded.endedAt, excluded.model, coalesce(excluded.effort, ''))
                                      > (endedAt, model, coalesce(effort, '')) THEN excluded.model ELSE model END,
                      effort = CASE WHEN (excluded.endedAt, excluded.model, coalesce(excluded.effort, ''))
                                      > (endedAt, model, coalesce(effort, '')) THEN excluded.effort ELSE effort END,
                      startedAt = min(startedAt, excluded.startedAt),
                      endedAt = max(endedAt, excluded.endedAt),
                      usd = max(usd, excluded.usd)
                    """, arguments: [run.agent, run.model, run.effort, start, end, run.dollars])
            }
        }
    }
}
