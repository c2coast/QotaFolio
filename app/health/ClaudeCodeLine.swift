import Foundation
import Kit

/// The line for Claude Code, from the connection: what is at the link's path, read against this app.
public nonisolated enum ClaudeCodeLine {
    public static func line(_ connection: Connection) -> HealthLine {
        func make(_ says: String, _ state: HealthLine.State, _ step: HealthLine.Step? = nil) -> HealthLine {
            HealthLine(part: .claudeCode, title: "Claude Code", says: says, state: state, step: step)
        }
        switch connection {
        case .connected:
            return make("Claude Code is connected to QotaFolio.", .ok)
        case .notConnected:
            return make(
                "Claude Code is not connected to QotaFolio.", .needsYou,
                .init(words: "Press Connect Claude Code in QotaFolio's Settings. A Claude Code session that is open then needs /reload-plugins.", action: .connectClaudeCode)
            )
        case .noClaudeCode:
            return make("This Mac has no Claude Code, so there is nothing to connect.", .ok)
        case .elsewhere(let path):
            return make(
                "Claude Code is connected to another copy of QotaFolio, at \(path).", .needsYou,
                .init(words: "Press Connect Claude Code in QotaFolio's Settings to connect it to this copy.", action: .connectClaudeCode)
            )
        case .taken:
            return make(
                "Something that is not QotaFolio's is where QotaFolio connects Claude Code, so QotaFolio leaves it alone.", .needsYou,
                .init(words: "Move ~/.claude/skills/qotafolio out of the way, then press Connect Claude Code in QotaFolio's Settings.")
            )
        }
    }
}
