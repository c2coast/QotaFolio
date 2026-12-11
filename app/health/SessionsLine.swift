import Foundation
import Kit

/// How many of the Claude Code sessions in the Room run on an account QotaFolio cannot see. Kit's `SessionWeek` and
/// `SessionAccounts` tell the cases apart, and the host counts them.
public nonisolated struct SessionsFact: Equatable, Sendable {
    /// Every session in the Room.
    public let count: Int
    /// Sessions whose week matches no signed-in account: they run on an account that QotaFolio has no sign in for.
    public let onUnknownAccount: Int
    /// Sessions whose plan has no all-models week, so there is no week to show for them.
    public let withoutWeek: Int

    public init(count: Int, onUnknownAccount: Int, withoutWeek: Int) {
        (self.count, self.onUnknownAccount, self.withoutWeek) = (count, onUnknownAccount, withoutWeek)
    }

    /// The facts for the weeks the sessions said, against the signed-in accounts. A session that has said no limits
    /// yet is counted and judged by neither case.
    public init(weeks: [SessionWeek], accounts: [Account], newest: [Reading]) {
        count = weeks.count
        withoutWeek = weeks.filter { $0 == .noWeek }.count
        onUnknownAccount = weeks.filter {
            guard case .resets = $0 else { return false }
            return SessionAccounts.falling(on: $0, among: accounts, newest: newest).isEmpty
        }.count
    }
}

/// The line for the sessions at work on an account QotaFolio cannot see.
public nonisolated enum SessionsLine {
    public static func line(_ fact: SessionsFact) -> HealthLine {
        func sessions(_ n: Int) -> String { n == 1 ? "1 Claude Code session" : "\(n) Claude Code sessions" }
        func make(_ says: String, _ state: HealthLine.State, _ step: HealthLine.Step? = nil) -> HealthLine {
            HealthLine(part: .sessions, title: "Sessions", says: says, state: state, step: step)
        }
        var says: [String] = []
        if fact.onUnknownAccount > 0 {
            let are = fact.onUnknownAccount == 1 ? "is at work on an account" : "are at work on accounts"
            says.append("\(sessions(fact.onUnknownAccount)) \(are) that QotaFolio cannot see.")
        }
        if fact.withoutWeek > 0 {
            let runs = fact.withoutWeek == 1 ? "runs" : "run"
            says.append("\(sessions(fact.withoutWeek)) \(runs) on a plan with no weekly limit, so QotaFolio has no week to show.")
        }
        if fact.onUnknownAccount > 0 {
            return make(says.joined(separator: " "), .needsYou, .init(words: "Add that account in QotaFolio, and its use shows here.", action: .addAccount))
        }
        if !says.isEmpty { return make(says.joined(separator: " "), .ok) }
        return make(fact.count == 0 ? "No Claude Code session is at work." : "Every Claude Code session at work runs on an account QotaFolio can see.", .ok)
    }
}
