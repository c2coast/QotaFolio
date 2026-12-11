import Foundation
import Kit

/// The line for Claude Code, from the connection: what is at the link's path, read against this app, and, when the
/// last press of Connect made no link, the system's words for why. A build that connects nothing, a development build
/// or a lane whose launch named no scratch home, has no connection and no line, as an identity with no login item has
/// no line for it.
public nonisolated enum ClaudeCodeLine {
    public static func line(_ connection: Connection?, failure: String? = nil) -> HealthLine? {
        func make(_ says: String, _ state: HealthLine.State, _ step: HealthLine.Step? = nil) -> HealthLine {
            HealthLine(part: .claudeCode, title: "Claude Code", says: says, state: state, step: step)
        }
        // A press that failed is said while the line still offers the press, so the person reads why it did nothing.
        let failed = failure.map { "QotaFolio could not connect Claude Code: \($0)." }
        let again = "Check that ~/.claude/skills is a folder you can write in, then press Connect Claude Code again."
        switch connection {
        case nil:
            return nil
        case .connected?:
            return make("Claude Code is connected to QotaFolio.", .ok)
        case .notConnected?:
            return make(
                failed ?? "Claude Code is not connected to QotaFolio.", .needsYou,
                .init(.connectClaudeCode, words: failed == nil ? "After you connect, type /reload-plugins in any Claude Code session that is already open." : again)
            )
        case .noClaudeCode?:
            return make("This Mac has no Claude Code, so there is nothing to connect.", .ok)
        case .elsewhere(let path)?:
            return make(
                failed ?? "Claude Code is connected to another copy of QotaFolio, at \(path).", .needsYou,
                .init(.connectClaudeCode, words: failed == nil ? nil : again)
            )
        case .taken?:
            return make(
                "Another file is already where QotaFolio connects Claude Code, so QotaFolio does not touch it.", .needsYou,
                .init(words: "Move ~/.claude/skills/qotafolio out of the way, then press Connect Claude Code in QotaFolio's Settings.")
            )
        case .readOnly?:
            return make(
                "QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot connect Claude Code.", .needsYou,
                .init(words: "Quit QotaFolio, move it to the Applications folder, open it from there, then press Connect Claude Code.")
            )
        }
    }
}
