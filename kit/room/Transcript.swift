import Foundation

// An agent's transcript as a card says it: each line the Room keeps becomes a unit, and repeats fold. A unit is
// a whole thing the agent said or did: a block of its prose, one action, one notice. The block it is writing
// and the tool it is running are its newest units. `Cards.swift` says what each unit holds.

extension Entry {
    /// The agent's units, oldest first. `kids` names its own agents as its family does, by their refs.
    func transcript(in block: Block, kids: [AgentRef: String]) -> [TranscriptUnit] {
        let a = agent
        var pieces = (a.lines ?? []).compactMap { piece($0.what, in: block, kids: kids) }
        if !a.status.ended, let doing = a.doing {
            if doing.phase == .writing, let writing = doing.writing, let said = writingProse(writing) {
                pieces.append(.prose(said))
            }
            // A tool shows its caption as the newest action while it runs. Its line comes when it ends.
            if doing.phase == .tool || doing.phase == .composing, let tool = doing.tool, let caption = tool.caption, !oneLine(caption).isEmpty {
                pieces.append(isLaunch(tool.name) ? .launch(count: 1, running: true) : .action(Act(tool.name, caption, result: nil, ok: nil, running: true)))
            }
        }
        return fold(pieces)
    }

    private func piece(_ what: Line.What, in block: Block, kids: [AgentRef: String]) -> Draft? {
        let who = { (id: String) -> String in
            guard let other = block.entry(id, in: home) else { return oneLine(id) }
            return other.key == block.root ? "lead" : kids[other.key] ?? other.agent.title.map(plain) ?? "agent"
        }
        switch what {
        case .said(let text):
            let said = sentences(tables(text))
            return said.isEmpty ? nil : .prose(said)
        case .ran(let tool, let caption, let result, let ok, _):
            return .action(Act(tool, caption, result: result, ok: ok, running: false))
        case .launched:
            return .launch(count: 1, running: false)
        case .ended(let id, let status, let text):
            let word = status.ended ? status.rawValue : "ended"
            let said = text.map(oneLine).flatMap { $0.isEmpty || $0 == word ? nil : $0 }
            return .notice("\(who(id)) \(word)" + (said.map { ": \($0)" } ?? ""), count: 1)
        case .message(let from, let text):
            var said = oneLine(text ?? "")
            if let m = said.wholeMatch(of: finishedCommand) { said = "“\(m.1)” finished" }
            let sender: String? = switch from {
            case nil, "task": nil
            case "user": "you"
            case let id?: who(id)
            }
            guard let sender else { return said.isEmpty ? nil : .notice(said, count: 1) }
            return .notice(said.isEmpty ? "a message from \(sender)" : "from \(sender): \(said)", count: 1)
        case .compacted(let before, let after):
            let sizes = before.map { ", \(thousands($0)) to \(thousands(after ?? 0))" } ?? ""
            return .notice("context compacted" + sizes, count: 1)
        case .other(let text):
            let said = oneLine(text ?? "")
            return said.isEmpty ? nil : .notice(said, count: 1)
        }
    }
}

/// A unit while the folds run. A line makes one with a count of 1.
private nonisolated enum Draft {
    case prose([String])
    case action(Act)
    case notice(String, count: Int)
    case launch(count: Int, running: Bool)
}

/// An action, and what its folds compare.
private nonisolated struct Act {
    var action: Action
    let tool: String
    /// The operation of an MCP tool, else empty.
    let op: String
    /// The name a run of one tool lists it by: a file's name, or a pattern.
    let listed: String?

    /// Tools whose caption is a file's path.
    static let pathTools: Set<String> = ["Read", "Edit", "Write", "NotebookEdit", "MultiEdit"]
    /// Tools whose run folds into one unit that lists what each touched.
    static let listing: Set<String> = ["Read", "Edit", "Write", "Grep", "Glob"]

    init(_ tool: String, _ caption: String?, result: String?, ok: Bool?, running: Bool) {
        let caption = oneLine(caption ?? "")
        var verb = tool, op = ""
        if let m = tool.wholeMatch(of: mcpTool) {
            let server = String(m.1).replacing(dashes, with: " ")
            verb = server.prefix(1).uppercased() + server.dropFirst()
            op = String(m.2).replacing("_", with: " ")
        }
        var object: Object? = caption.isEmpty ? nil : .text(caption)
        var listed: String? = Act.listing.contains(tool) && !caption.isEmpty ? caption : nil
        switch tool {
        case _ where Act.pathTools.contains(tool) && !caption.isEmpty:
            let path = shortPath(caption)
            object = .path(path)
            listed = path.contains(" ") ? path : path.split(separator: "/").last.map(String.init) ?? path
        case "Bash":
            verb = "$"
            let command = caption.replacing(leadingCd, with: "")
            // A raw command, not a description of one: it does not start in capitals, or it chains or nests.
            let raw = command.first.map { !$0.isUppercase } ?? false || command.contains(chained)
            object = command.isEmpty ? nil : raw ? .command(command) : .text(command)
        case "ToolSearch":
            object = caption.isEmpty ? nil : .text(caption.replacing(selectPrefix, with: ""))
        case "WebFetch":
            object = caption.isEmpty ? nil : .text(caption.replacing(scheme, with: ""))
        default:
            break
        }
        if !op.isEmpty { object = .text(caption.isEmpty ? op : "\(op) \(caption)") }
        var said = oneLine(result ?? "")
        var failed = ok == false || ["error", "failed", "interrupted"].contains(said)
        if let exit = said.wholeMatch(of: exitCode) {
            if exit.1 != "0" {
                failed = true
                said = "exit \(exit.1)"
            } else {
                said = exit.2.map(String.init) ?? ""
            }
        }
        if ["ok", "done", "launched", "completed", "image", "in the background"].contains(said) { said = "" }
        said = said.replacing(newFile, with: "new")
        if said.wholeMatch(of: noLines) != nil { said = "" }
        action = Action(verb, object, result: said.isEmpty ? nil : said, failed: failed, running: running)
        (self.tool, self.op, self.listed) = (tool, op, listed)
    }

    /// Takes a later run of the same action: its count adds, and its result and its state are the newest.
    mutating func again(_ later: Act) {
        action.count += later.action.count
        action.result = later.action.result
        action.failed = later.action.failed
        action.running = later.action.running
    }
}

private func isLaunch(_ tool: String) -> Bool { tool == "Agent" || tool == "Task" }

/// The folds, in the order the units came.
private func fold(_ pieces: [Draft]) -> [TranscriptUnit] {
    var out: [Draft] = []
    for piece in pieces {
        switch piece {
        case .prose(let said):
            if case .prose(let last) = out.last, last == said { continue }
            out.append(.prose(said))
        case .notice(let text, _):
            var count = 1
            if let j = out.firstIndex(where: { if case .notice(text, _) = $0 { true } else { false } }), case .notice(_, let n) = out[j] {
                count = n + 1
                out.remove(at: j)
            }
            out.append(.notice(text, count: count))
        case .launch:
            out.append(piece)
        case .action(let act):
            if case .action(var prev) = out.last, merge(&prev, act) {
                out[out.count - 1] = .action(prev)
                continue
            }
            out.append(.action(act))
        }
    }
    return units(foldingLaunches(out))
}

/// Folds an action into the one before it: the same action again, a run of one MCP operation, or a run of a
/// listing tool. True when it folded.
private func merge(_ prev: inout Act, _ act: Act) -> Bool {
    if prev.action.verb == act.action.verb && prev.action.object == act.action.object {
        prev.again(act)
        return true
    }
    guard prev.tool == act.tool, !prev.action.failed, !act.action.failed else { return false }
    if !act.op.isEmpty, act.op == prev.op {
        prev.action.object = .text(act.op)
        prev.again(act)
        prev.action.result = nil
        return true
    }
    if let name = act.listed, let first = prev.listed {
        var names: [String] = if case .files(let names) = prev.action.object { names } else { [first] }
        if !names.contains(name) { names.append(name) }
        prev.action.object = .files(names)
        prev.action.result = nil
        // A list is not one action run again, so it says no count.
        prev.action.count = 1
        prev.action.running = act.action.running
        return true
    }
    return false
}

/// Every launch folds into one unit, `Launched 3 agents`, at the newest launch's place: the card's family shows them.
private func foldingLaunches(_ drafts: [Draft]) -> [Draft] {
    let launches = drafts.indices.filter { if case .launch = drafts[$0] { true } else { false } }
    guard let newest = launches.last, case .launch(_, let running) = drafts[newest] else { return drafts }
    return drafts.indices.compactMap { i in
        guard case .launch = drafts[i] else { return drafts[i] }
        return i == newest ? .launch(count: launches.count, running: running) : nil
    }
}

private func units(_ drafts: [Draft]) -> [TranscriptUnit] {
    let newestProse = drafts.lastIndex { if case .prose = $0 { true } else { false } }
    return drafts.enumerated().map { i, draft in
        switch draft {
        case .prose(let said): .prose(sentences: said, newest: i == newestProse)
        case .action(let act): .action(act.action)
        case .notice(let text, let count): .notice(text: text, count: count)
        case .launch(let n, let running): .action(Action("Launched", .text("\(n) agent\(n == 1 ? "" : "s")"), running: running))
        }
    }
}

// MARK: - Text

/// A path as a card says it: a worktree's own folder and the home folder go, and two segments stay. A path with a space
/// stays whole past those, since its segments cannot be told from its words.
func shortPath(_ path: String) -> String {
    var p = path
    if let r = p.firstRange(of: worktree) { p.removeSubrange(r) }
    p = p.replacing(homePrefix, with: "~/")
    guard !p.contains(" ") else { return p }
    let parts = p.split(separator: "/")
    return parts.suffix(2).joined(separator: "/")
}

private func thousands(_ tokens: Int) -> String { "\(Int((Double(tokens) / 1000).rounded()))k" }

// The patterns, each made once. A pattern written inside a function is made again at every call, and compiles its
// program again at its first match. A Regex compiles its program once and publishes it atomically, and these are
// never changed, so sharing them is safe; Regex is not Sendable, so Swift 6 needs nonisolated(unsafe) to share one.
nonisolated(unsafe) private let finishedCommand = /Background command "(.*)" completed \(exit code 0\)\.?/
nonisolated(unsafe) private let mcpTool = /mcp__(?:plugin_[^_]+_)?([^_]+(?:[-_][^_]+)*?)__(.+)/
nonisolated(unsafe) private let dashes = /[-_]+/
nonisolated(unsafe) private let leadingCd = /^cd\s+\S+\s*&&\s*/
nonisolated(unsafe) private let chained = /&&|\|\||<<|\$\(|;\s/
nonisolated(unsafe) private let selectPrefix = /^select:/
nonisolated(unsafe) private let scheme = /^https?:\/\//
nonisolated(unsafe) private let exitCode = /exit (\d+)(?: · (.*))?/
nonisolated(unsafe) private let newFile = /^new · \d+ lines?$/
nonisolated(unsafe) private let noLines = /0 lines?/
nonisolated(unsafe) private let worktree = /^.*?\/worktrees\/[^\/]+\//
nonisolated(unsafe) private let homePrefix = /^\/Users\/[^\/]+\//
