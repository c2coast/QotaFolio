import Foundation
internal import GRDB
import Kit

nonisolated extension Recorder {
    /// Keeps what one post of a seat spent and the runs it says, in one transaction. The runs are kept by the rule of
    /// Runs.swift, with a week or without one.
    ///
    /// A `Spent` with no week keeps neither its dollars nor its finished agents: its session never
    /// said which week it spends from. A session on a local model says no week, and Claude Code prices a
    /// model it does not know at Opus's rates, so what such a session says it cost is no plan's spend.
    ///
    /// Each part of `dollars` is added to the row of its minute, week and model, so every write is an
    /// addition and two writes in either order leave the same rows. The minute is the whole minutes since
    /// 1970 of `at`, and the week is the session's reset in whole seconds. A part below zero is kept as it
    /// is, because the next post evens it out.
    ///
    /// Each finished agent is kept under its id, as the run that ended first: its model, its effort, its
    /// start, its end and its cost, whole. An agent that is resumed ends again with a cost that holds both
    /// runs, and an end that holds the wait between them, and a `/clear` sets its cost back to zero, so
    /// only the first run pairs a cost with the time that bought it. At one end the larger cost stays, so
    /// two writes in either order leave the same row. Kit's `Room` makes every value this keeps, and the
    /// table's checks refuse a cost that is not above zero and an end before its start.
    public func add(_ spent: Spent) async throws {
        guard spent.week != nil || !spent.runs.isEmpty else { return }
        try await db.write { db in
            if let week = spent.week { try Self.add(spent, week, db) }
            try Self.keep(spent.runs, at: spent.at, db)
        }
    }

    private static func add(_ spent: Spent, _ week: ResetTime, _ db: Database) throws {
        let minute = Int64((spent.at.timeIntervalSince1970 / 60).rounded(.down))
        let reset = Int64(week.instant.timeIntervalSince1970.rounded())
        for (model, usd) in spent.dollars.sorted(by: { $0.key < $1.key }) {
            try db.execute(sql: """
                INSERT INTO spend (minute, week, model, usd) VALUES (?, ?, ?, ?)
                ON CONFLICT (minute, week, model) DO UPDATE SET usd = usd + excluded.usd
                """, arguments: [minute, reset, model, usd])
        }
        for run in spent.finished {
            try db.execute(sql: """
                INSERT INTO agentRun (agent, model, effort, startedAt, endedAt, usd) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT (agent) DO UPDATE SET model = excluded.model, effort = excluded.effort,
                  startedAt = excluded.startedAt, endedAt = excluded.endedAt, usd = excluded.usd
                WHERE excluded.endedAt < endedAt OR (excluded.endedAt = endedAt AND excluded.usd > usd)
                """, arguments: [run.agent, run.model, run.effort, run.startedAt.timeIntervalSince1970,
                                 run.endedAt.timeIntervalSince1970, run.dollars])
        }
    }
}
