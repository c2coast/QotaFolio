import Darwin
import Foundation
@testable import Hub
import Kit
import Testing

/// What the hub reads from a posting process's command line. The pane's command line is the one Claude Code
/// 2.1.334 handed iTerm2 for a teammate, as the stand-in `it2` recorded it on 10 December 2026, with its
/// session ids made up.
@Suite("A Claude Code process's command line")
struct ClaudeFlagsTests {
    static let pane = [
        "/opt/claude/2.1.334", "--agent-id", "leafmate@session-1a2b3c4d",
        "--agent-name", "leafmate", "--team-name", "session-1a2b3c4d", "--agent-color", "blue",
        "--parent-session-id", "0b6c1e2f-lead", "--lead-verify-key", "k", "--agent-type", "general-purpose",
        "--permission-mode", "default", "--effort", "high", "--settings", "{}", "--plugin-dir", "/tmp/plugin",
        "--model", "haiku",
    ]

    static func session(_ json: String) throws -> SessionSaid {
        try JSONDecoder().decode(SessionSaid.self, from: Data(json.utf8))
    }

    @Test("A teammate's pane names its lead's session and its own name in the team, and no session name")
    func pane() throws {
        let filled = ClaudeFlags(Self.pane).fill(try Self.session(#"{"id": "pane-1", "name": null, "lead": null, "member": null}"#))
        #expect(filled.lead == "0b6c1e2f-lead")
        #expect(filled.member == "leafmate")
        #expect(filled.name == nil)
    }

    @Test("A person's name for the session is read with -n, --name and --name=, and the last one counts")
    func name() {
        #expect(ClaudeFlags(["claude", "-n", "qotafolio-c6"]).name == "qotafolio-c6")
        #expect(ClaudeFlags(["claude", "--name", "qotafolio-c6", "-p", "hello"]).name == "qotafolio-c6")
        #expect(ClaudeFlags(["claude", "--name=qotafolio-c6"]).name == "qotafolio-c6")
        #expect(ClaudeFlags(["claude", "-n", "first", "--name", "second"]).name == "second")
    }

    @Test("A word that only looks like a flag is no flag: a program named -n, a flag with no value, and words after --")
    func notFlags() {
        #expect(ClaudeFlags(["-n", "program"]) == ClaudeFlags([]))
        #expect(ClaudeFlags(["claude", "--agent-name"]) == ClaudeFlags([]))
        #expect(ClaudeFlags(["claude", "--name="]) == ClaudeFlags([]))
        #expect(ClaudeFlags(["claude", "--", "-n", "in the prompt"]) == ClaudeFlags([]))
        #expect(ClaudeFlags(["claude", "-p", "use -n to name it"]) == ClaudeFlags([]))
    }

    @Test("A value in the post wins over an argument")
    func postWins() throws {
        let posted = try Self.session(#"{"id": "s", "name": "posted", "lead": "posted-lead", "member": "posted-member"}"#)
        #expect(ClaudeFlags(Self.pane + ["-n", "argued"]).fill(posted) == posted)
    }

    @Test("The kernel gives a process's arguments as it was started")
    func kernel() {
        #expect(ProcessTable.arguments(of: getpid()) == CommandLine.arguments)
        #expect(ProcessTable.arguments(of: 0) == nil)
    }
}
