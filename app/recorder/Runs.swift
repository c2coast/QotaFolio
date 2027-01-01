import Foundation
internal import GRDB
import Kit

/// The table `run`: a row for each turn, which Kit's `Run` describes. The app says a turn again as it goes on, and after a
/// restart, and two copies of the mod can each have heard a part of one turn. So a write can hold less of a turn than its
/// row does.
nonisolated extension Recorder {
    /// How long a run is kept: thirty days from its end.
    private static let kept: TimeInterval = 30 * 86_400

    /// What is true of a turn whichever entry says it, so an entry that lacks one takes it from the other.
    private static let shared: Set<String> = ["parent", "type", "workflow", "background", "opened", "answerChars", "briefChars"]

    /// The runs that ended at a moment or later, oldest first. A store that an earlier version wrote, opened to read only,
    /// has none, and in one from before the table had `steps`, `firstRead` and `lastOutput` they are nil.
    public func runs(since start: Date) async throws -> [Run] {
        try await db.read { db in
            guard try db.tableExists("run") else { return [] }
            return try Row.fetchAll(db, sql: "SELECT * FROM run WHERE endedAt >= ? ORDER BY endedAt, turn", arguments: [start.timeIntervalSince1970])
                .map(Self.run)
        }
    }

    /// Keeps the runs of one post, inside the caller's transaction, and deletes each that ended more than thirty days
    /// before `now`.
    ///
    /// A turn has one row, and it is the latest entry whole, because pieces of two do not fit each other. One entry is later
    /// than another by its requests, then by having an outcome, then by its end, then by its output, then by its steps: a
    /// request's tool calls are known a moment after its tokens, and a post can go between. Only what `shared` names is filled
    /// from an earlier one. So writes in any order leave the same row.
    static func keep(_ runs: [Run], at now: Date, _ db: Database) throws {
        guard !runs.isEmpty else { return }
        for run in runs {
            let row = columns(run)
            let set = row.map { name, _ in "\(name) = " + (shared.contains(name) ? "coalesce(excluded.\(name), \(name))" : "excluded.\(name)") }
            try db.execute(sql: """
                INSERT INTO run (\(row.map(\.key).joined(separator: ", "))) VALUES (\(row.map { _ in "?" }.joined(separator: ", ")))
                ON CONFLICT (turn) DO UPDATE SET \(set.joined(separator: ", "))
                WHERE (excluded.requests, excluded.outcome IS NOT NULL, excluded.endedAt, excluded.output, coalesce(excluded.steps, -1))
                  > (requests, outcome IS NOT NULL, endedAt, output, coalesce(steps, -1))
                """, arguments: StatementArguments(row.map(\.value)))
            let filled = row.filter { shared.contains($0.key) }
            try db.execute(sql: "UPDATE run SET \(filled.map { "\($0.key) = coalesce(\($0.key), ?)" }.joined(separator: ", ")) WHERE turn = ?",
                           arguments: StatementArguments(filled.map(\.value) + [run.turn]))
        }
        try db.execute(sql: "DELETE FROM run WHERE endedAt < ?", arguments: [now.timeIntervalSince1970 - kept])
    }

    private static func columns(_ run: Run) -> [(key: String, value: (any DatabaseValueConvertible)?)] {
        [
            ("turn", run.turn), ("agent", run.agent), ("conversation", run.conversation), ("parent", run.parent),
            ("kind", run.kind.rawValue), ("type", run.type.map(name)), ("workflow", run.workflow), ("background", run.background),
            ("opened", run.opened?.rawValue), ("whole", run.whole), ("model", run.model), ("effort", run.effort),
            ("startedAt", run.startedAt.timeIntervalSince1970), ("endedAt", run.endedAt.timeIntervalSince1970),
            ("outcome", run.outcome?.rawValue), ("requests", run.requests), ("first", run.first), ("last", run.last),
            ("input", run.tokens.input), ("written5m", run.tokens.written5m), ("written1h", run.tokens.written1h),
            ("read", run.tokens.read), ("output", run.tokens.output), ("steps", run.steps), ("firstRead", run.firstRead),
            ("lastOutput", run.lastOutput), ("answerChars", run.answerChars), ("parentAtStart", run.parentAtStart), ("parentAtEnd", run.parentAtEnd), ("briefChars", run.briefChars),
        ]
    }

    /// An agent type as the store keeps it. A person names his own agents, so an email address in it goes, as it does from
    /// a provider's answer, before the name is cut at 100 characters.
    private static func name(_ type: String) -> String {
        String(String(decoding: EmailAddress.removed(from: Data(type.utf8)), as: UTF8.self).prefix(100))
    }

    private static func run(_ row: Row) -> Run {
        /// A word of a later build, which this one does not know, reads as unknown.
        func word<Word: LenientWord>(_ said: String?) -> Word? { said.map { Word(rawValue: $0) ?? .unknown } }
        return Run(
            turn: row["turn"], agent: row["agent"], conversation: row["conversation"], parent: row["parent"],
            kind: word(row["kind"]) ?? .unknown, type: row["type"], workflow: row["workflow"], background: row["background"],
            opened: word(row["opened"]), whole: row["whole"], model: row["model"], effort: row["effort"],
            startedAt: Date(timeIntervalSince1970: row["startedAt"]), endedAt: Date(timeIntervalSince1970: row["endedAt"]),
            outcome: word(row["outcome"]), requests: row["requests"], first: row["first"], last: row["last"],
            tokens: Run.Tokens(input: row["input"], written5m: row["written5m"], written1h: row["written1h"], read: row["read"], output: row["output"]),
            steps: row["steps"], firstRead: row["firstRead"], lastOutput: row["lastOutput"],
            answerChars: row["answerChars"], parentAtStart: row["parentAtStart"], parentAtEnd: row["parentAtEnd"],
            briefChars: row["briefChars"])
    }
}
