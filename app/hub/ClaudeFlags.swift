import Kit

/// What only a Claude Code process's own command line says of its session. No interface gives a mod these,
/// so the mod posts them empty, and the hub reads them from the arguments of the process that posted, once
/// for each process. A value in the post wins over an argument.
///
/// Every word of Claude Code's command line that the app reads is in this file. They are Claude Code's own
/// flags, as builds 2.1.332, 2.1.334 and 2.1.341 start a session:
///
/// - `-n <name>` or `--name <name>`: the name a person gave the session as it started. A later `/rename`
///   shows in no argument, so the Room keeps the first name.
/// - `--agent-name <name>`: a teammate in a pane of its own, which its lead starts as a new process. It is
///   the teammate's name in the team, the name the lead's own post gives the teammate.
/// - `--parent-session-id <id>`: the same teammate's lead's session id.
///
/// Each is read in the form `--flag value` and in the form `--flag=value`. When a flag comes twice, the last
/// one counts, as Claude Code reads it.
nonisolated struct ClaudeFlags: Equatable {
    var name: String?
    var lead: String?
    var member: String?

    /// The flags of a whole command line, its program first.
    init(_ arguments: [String]) {
        var rest = arguments.dropFirst()[...]
        while let argument = rest.popFirst(), argument != "--" {
            let parts = argument.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard let field = Self.field(String(parts[0])) else { continue }
            let value = parts.count == 2 ? String(parts[1]) : rest.popFirst()
            self[keyPath: field] = value?.isEmpty == false ? value : nil
        }
    }

    private static func field(_ flag: String) -> WritableKeyPath<ClaudeFlags, String?>? {
        switch flag {
        case "-n", "--name": \.name
        case "--agent-name": \.member
        case "--parent-session-id": \.lead
        default: nil
        }
    }

    /// The session as posted, with what the post left empty filled from the command line.
    func fill(_ session: SessionSaid) -> SessionSaid {
        var session = session
        session.name = session.name ?? name
        session.lead = session.lead ?? lead
        session.member = session.member ?? member
        return session
    }
}
