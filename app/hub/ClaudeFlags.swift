import Kit

/// What only a Claude Code process's own command line says of its session. No interface gives a mod these,
/// so the mod says none of them, and the hub reads them from the arguments of the process that posted, once
/// for each process. A value in the post wins over an argument.
///
/// Every word of Claude Code's command line that the app reads is in this file. They are Claude Code's own
/// flags, as builds 2.1.332, 2.1.334 and 2.1.341 start a session:
///
/// - `-n <name>` or `--name <name>`: the name a person gave the session as it started. A later `/rename`
///   shows in no argument, so the Room keeps the first name.
/// - `--agent-id <name>@<team>`: a teammate in a pane of its own, which its lead starts as a new process. It is
///   the teammate's id in its team, the id the lead's own post gives the teammate, and it is how the Room finds the
///   lead. The Room does not find the lead by the same command line's `--parent-session-id`. That flag is the id the
///   lead had at the launch, and Claude Code gives the lead a new id at a `/clear` that the lead's posts never name.
///
/// Each is read in the form `--flag value` and in the form `--flag=value`. When a flag comes twice, the last
/// one counts, as Claude Code reads it.
nonisolated struct ClaudeFlags: Equatable {
    var name: String?
    var teammate: String?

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
        case "--agent-id": \.teammate
        default: nil
        }
    }

    /// The session as posted, with what the post left empty filled from the command line.
    func fill(_ session: SessionSaid) -> SessionSaid {
        var session = session
        session.name = session.name ?? name
        session.teammate = session.teammate ?? teammate
        return session
    }
}
