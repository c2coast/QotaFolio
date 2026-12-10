import Foundation

extension Room {
    /// The text of `room`, or of `room <agent>` when `agent` is set.
    ///
    /// - `ancestors`: the asker's process and its ancestors, nearest first. The asker's room is the room
    ///   of the first seat among them. With none, `room` prints every room, the most recently active
    ///   first, and `room <agent>` looks in the most recently active one.
    /// - `agent`: a number, `lead`, or a name or description, whole or in part.
    /// - `width`: the terminal's columns. Each line is cut to it. Nil cuts nothing.
    /// - `now` and `zone`: the moment of the question, in milliseconds since 1970, and the clock's zone.
    public func text(for ancestors: [Int32], agent: String?, width: Int?, at now: Int64, zone: TimeZone) -> String {
        let blocks = room(for: ancestors, at: now).map { [$0] } ?? rooms(at: now)
        let words = RoomWords(now: now, zone: zone)
        var out: [String]
        if blocks.isEmpty {
            out = ["room: no Claude Code session is in the Room."]
        } else if let agent {
            out = words.answer(agent, in: blocks[0])
        } else {
            out = blocks.map { words.list($0).joined(separator: "\n") }
        }
        if let width { out = out.map { $0.split(separator: "\n", omittingEmptySubsequences: false).map { clip(String($0), width) }.joined(separator: "\n") } }
        return out.joined(separator: "\n\n") + "\n"
    }
}

/// How the Room says a room and an agent, at one moment.
private nonisolated struct RoomWords {
    let now: Int64
    let calendar: Calendar

    init(now: Int64, zone: TimeZone) {
        self.now = now
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        self.calendar = calendar
    }

    /// The most lines an agent's view shows: its last twenty.
    static let window = 20
    /// The longest name, caption and quoted sentence a row prints.
    static let nameMax = 40, captionMax = 90, quoteMax = 80
    /// Tools whose caption is a file's path, which prints bare.
    static let pathTools: Set<String> = ["Read", "Write", "Edit", "MultiEdit", "NotebookEdit"]

    // MARK: - room

    func list(_ block: Block) -> [String] {
        [header(block)] + block.tree.map { row($0.entry, in: block, depth: $0.depth, listed: true) }
    }

    /// "room · qotafolio-c6 · 14:32:05 · 10 agents: 8 at work, 1 finished, 1 failed"
    func header(_ block: Block) -> String {
        let session = block.session
        let name = session.name ?? session.cwd.map { URL(filePath: $0).lastPathComponent } ?? String(session.id.prefix(8))
        let agents = block.tree.dropFirst().map(\.entry)
        var counts: [String] = []
        let kinds: [(String, (Entry) -> Bool)] = [
            ("at work", { !$0.agent.status.ended && ($0.agent.status != .idle || self.waitingOnOwn($0, in: block) > 0) }),
            ("idle", { $0.agent.status == .idle && self.waitingOnOwn($0, in: block) == 0 }),
            ("finished", { $0.agent.status == .finished }), ("failed", { $0.agent.status == .failed }),
            ("stopped", { $0.agent.status == .stopped }),
        ]
        for (word, says) in kinds {
            let n = agents.filter(says).count
            if n > 0 { counts.append("\(n) \(word)") }
        }
        let count = agents.isEmpty ? "no agents" : "\(agents.count) agent\(agents.count == 1 ? "" : "s"): \(counts.joined(separator: ", "))"
        return "room · \(clean(name)) · \(clock(now)) · \(count)"
    }

    /// One agent in a line: its label, model and effort, context, and what it is doing.
    func row(_ entry: Entry, in block: Block, depth: Int, listed: Bool) -> String {
        let a = entry.agent
        let model = (a.model.map(shortModel) ?? "?") + (a.effort.map { " \(clean($0))" } ?? "")
        return String(repeating: "  ", count: depth) + [label(entry), model, fullness(a.context), doing(entry, in: block, listed: listed)]
            .joined(separator: " · ")
    }

    func label(_ entry: Entry) -> String {
        guard let number = entry.number else { return entry.key.agent == "main" ? "lead" : name(entry.agent) }
        return "\(number) \(name(entry.agent))"
    }

    func name(_ a: AgentSaid) -> String {
        clip(clean(a.name ?? a.description ?? a.type ?? String(a.id.prefix(8))), Self.nameMax)
    }

    func fullness(_ context: AgentSaid.Context?) -> String {
        guard let tokens = context?.tokens else { return "ctx –" }
        guard let window = context?.window, window > 0 else { return "\(Int((Double(tokens) / 1000).rounded()))k" }
        return "\(Int((100 * Double(tokens) / Double(window)).rounded()))%"
    }

    func doing(_ entry: Entry, in block: Block, listed: Bool) -> String {
        let a = entry.agent
        if a.status.ended {
            guard let endedAt = a.endedAt else { return a.status.rawValue }
            guard listed else { return "\(a.status.rawValue) at \(clock(endedAt)), after \(duration(endedAt - a.startedAt))" }
            let said = (a.status == .finished ? a.answer : a.failure).map(firstSentence) ?? ""
            return "\(a.status.rawValue) \(ago(endedAt))" + (said.isEmpty ? "" : ": \"\(said)\"")
        }
        guard let doing = a.doing else { return a.status.rawValue }
        return phrase(doing, of: entry, in: block, listed: listed) + " · " + duration(now - doing.since)
    }

    func phrase(_ doing: AgentSaid.Doing, of entry: Entry, in block: Block, listed: Bool) -> String {
        let tool = doing.tool
        switch doing.phase {
        case .calling: return "waiting for the model"
        case .thinking: return "thinking"
        case .writing:
            let said = listed ? (doing.writing?.head).map(firstSentence) ?? "" : ""
            return said.isEmpty ? "writing" : "writing \"\(said)\""
        case .composing:
            if tool?.name == "Agent" || tool?.name == "Task" {
                return "about to launch an agent" + ((tool?.caption).map { " \"\(clip(clean($0), Self.captionMax))\"" } ?? "")
            }
            return "about to run " + call(tool?.name, tool?.caption)
        case .tool:
            let others = tool?.others ?? 0
            return "running " + call(tool?.name, tool?.caption) + (others > 0 ? " and \(others) more" : "")
        case .waiting:
            let working = block.kids(of: entry).filter { !$0.agent.status.ended }.count
            return working > 1 ? "waiting on \(working) of its agents" : working == 1 ? "waiting on its agent" : "waiting"
        case .compacting: return "compacting its context"
        case .idle:
            let working = waitingOnOwn(entry, in: block)
            return working > 1 ? "waiting on \(working) of its agents" : working == 1 ? "waiting on its agent" : "idle"
        case .ended, .unknown: return entry.agent.status.rawValue
        }
    }

    /// How many of an agent's own agents are at work, when its own turn has ended and it is not ended: it waits on them.
    func waitingOnOwn(_ entry: Entry, in block: Block) -> Int {
        let a = entry.agent
        guard !a.status.ended, a.doing?.phase == .idle else { return 0 }
        return block.kids(of: entry).filter { !$0.agent.status.ended }.count
    }

    /// `Bash "Run the plugin rule"`, or `Write plugin/mod/room.ts` for a tool whose caption is a path.
    func call(_ tool: String?, _ caption: String?) -> String {
        let tool = clean(tool ?? "a tool")
        guard let caption, !clean(caption).isEmpty else { return tool }
        let shown = clip(clean(caption), Self.captionMax)
        return Self.pathTools.contains(tool) ? "\(tool) \(shown)" : "\(tool) \"\(shown)\""
    }

    // MARK: - room <agent>

    /// The agent the query names, or what Claude can do next when it names none or several.
    func answer(_ query: String, in block: Block) -> [String] {
        let found = matches(query, in: block)
        if found.count == 1 { return [agent(found[0], in: block).joined(separator: "\n")] }
        let quoted = "\"\(clean(query))\""
        if found.isEmpty {
            return ["room: no agent here matches \(quoted). Name one by its number:\n" + list(block).joined(separator: "\n")]
        }
        let rows = found.map { "  " + row($0, in: block, depth: 0, listed: true) }
        return ["room: \(found.count) agents match \(quoted). Name one by its number:\n" + rows.joined(separator: "\n")]
    }

    /// `lead`, a number, a name or a description said whole, else one that holds the query. Case is ignored.
    func matches(_ query: String, in block: Block) -> [Entry] {
        let want = query.trimmingCharacters(in: .whitespaces).lowercased()
        let all = block.tree.map(\.entry)
        if want == "lead" { return Array(all.prefix(1)) }
        if let number = Int(want) { return all.filter { $0.number == number } }
        let words = { (e: Entry) in [e.agent.name, e.agent.description].compactMap { $0?.lowercased() } }
        let whole = all.dropFirst().filter { words($0).contains(want) || $0.key.agent.lowercased() == want }
        return whole.isEmpty ? all.dropFirst().filter { words($0).contains { $0.contains(want) } } : whole
    }

    /// One agent: its row, who launched it and its agents, then its whole answer once it finished, or
    /// else its last lines.
    func agent(_ entry: Entry, in block: Block) -> [String] {
        let a = entry.agent
        var out = [row(entry, in: block, depth: 0, listed: false)]
        var second = block.parent(of: entry).map { "launched by \(label(short: $0)) at \(clock(a.startedAt))" }
            ?? "started at \(clock(a.startedAt))"
        let kids = block.kids(of: entry).map { kid in
            label(short: kid) + (kid.agent.status.ended ? " (\(kid.agent.status.rawValue))" : "")
        }
        if !kids.isEmpty { second += " · its agents: " + kids.joined(separator: ", ") }
        out.append(second)
        if a.status.ended, let answer = a.answer, !answer.isEmpty {
            return out + ["Its answer:", cleanBlock(answer)]
        }
        out += (a.lines ?? []).suffix(Self.window).map { "\(clock($0.t))  \(said($0.what, home: entry.home, in: block))" }
        if let doing = a.doing, doing.phase == .writing, !a.status.ended, let head = doing.writing?.head, !clean(head).isEmpty {
            out.append("\(clock(doing.since))  writing: \(clean(head))")
        }
        if a.status.ended, let failure = a.failure, !failure.isEmpty {
            out.append("Why it \(a.status.rawValue): \(clean(failure))")
        }
        return out
    }

    /// "lead", or the agent's number alone.
    func label(short entry: Entry) -> String {
        entry.number.map(String.init) ?? (entry.key.agent == "main" ? "lead" : name(entry.agent))
    }

    func said(_ what: Line.What, home: String, in block: Block) -> String {
        let who = { (id: String) in block.entry(id, in: home).map { label(short: $0) } }
        switch what {
        case .said(let text): return clean(text)
        case .ran(let tool, let caption, let result, let ok, let ms):
            let after = [result.map(clean), ok == false ? "failed" : nil, ms.flatMap { $0 >= 1000 ? duration($0) : nil }]
                .compactMap { $0 }.filter { !$0.isEmpty }
            return call(tool, caption) + (after.isEmpty ? "" : " → " + after.joined(separator: " · "))
        case .launched(let agent, let text):
            return ["launched", who(agent), text.map { "\"\(clean($0))\"" }].compactMap { $0 }.joined(separator: " ")
        case .ended(let agent, let status, let text):
            let head = "\(who(agent) ?? "an agent") \(status.rawValue)"
            return text.map { head + ": " + clean($0) } ?? head
        case .message(let from, let text):
            let sender = from.map { who($0) ?? clean($0) }.map { "from \($0)" } ?? "a message"
            return "\(sender): \(clean(text ?? ""))"
        case .compacted(let before, let after):
            guard let before, let after else { return "compacted its context" }
            return "compacted its context from \(thousands(before)) to \(thousands(after)) tokens"
        case .other(let text): return clean(text ?? "")
        }
    }

    // MARK: - Small words

    /// "14:32:05", in the clock's zone.
    func clock(_ ms: Int64) -> String {
        let c = calendar.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSince1970: Double(ms) / 1000))
        return [c.hour ?? 0, c.minute ?? 0, c.second ?? 0].map { $0 < 10 ? "0\($0)" : "\($0)" }.joined(separator: ":")
    }

    /// "40s ago", "2m ago".
    func ago(_ ms: Int64) -> String {
        let s = max(0, (now - ms) / 1000)
        return s < 60 ? "\(s)s ago" : "\(s / 60)m ago"
    }

    /// "12s", "4m11s", "1h05m".
    func duration(_ ms: Int64) -> String {
        let s = max(0, ms / 1000)
        if s < 60 { return "\(s)s" }
        let m = s / 60
        if m < 60 { return "\(m)m\(s % 60 < 10 ? "0" : "")\(s % 60)s" }
        return "\(m / 60)h\(m % 60 < 10 ? "0" : "")\(m % 60)m"
    }

    func thousands(_ tokens: Int) -> String { "\(Int((Double(tokens) / 1000).rounded()))k" }

    /// "opus-5-5" for "claude-opus-5-5-20261001" or "claude-opus-5-5[1m]".
    func shortModel(_ model: String) -> String {
        var m = clean(model)
        if m.hasPrefix("claude-") { m.removeFirst(7) }
        if m.hasSuffix("[1m]") { m.removeLast(4) }
        if let dash = m.lastIndex(of: "-"), m[m.index(after: dash)...].count == 8, m[m.index(after: dash)...].allSatisfy(\.isNumber) {
            m = String(m[..<dash])
        }
        return m
    }

    /// The text's first sentence, at most `quoteMax` characters.
    func firstSentence(_ text: String) -> String {
        let text = clean(text)
        var end = text.endIndex
        var i = text.startIndex
        while i < text.endIndex {
            let next = text.index(after: i)
            if ".!?".contains(text[i]), next == text.endIndex || text[next] == " " {
                end = next
                break
            }
            i = next
        }
        return clip(String(text[..<end]), Self.quoteMax)
    }
}

/// Another agent's words, safe to print into a Claude's context: one line, with `<` and `>` turned away.
private func clean(_ text: String) -> String {
    unmarked(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// A whole answer, safe to print: its lines kept, with `<` and `>` turned away.
private func cleanBlock(_ text: String) -> String {
    text.split(separator: "\n", omittingEmptySubsequences: false)
        .map { line in
            var line = unmarked(String(line))
            while line.last?.isWhitespace == true { line.removeLast() }
            return line
        }
        .joined(separator: "\n").trimmingCharacters(in: .newlines)
}

/// The text with `<` and `>` turned to `‹` and `›`, and each control character to a space.
private func unmarked(_ text: String) -> String {
    var out = String.UnicodeScalarView()
    for scalar in text.unicodeScalars {
        switch scalar {
        case "<": out.append("‹")
        case ">": out.append("›")
        case _ where scalar.properties.generalCategory == .control || scalar == "\u{2028}" || scalar == "\u{2029}": out.append(" ")
        default: out.append(scalar)
        }
    }
    return String(out)
}

/// The text cut to `n` characters, its last one `…`.
private func clip(_ text: String, _ n: Int) -> String {
    guard text.count > n else { return text }
    var cut = String(text.prefix(max(0, n - 1)))
    while cut.last?.isWhitespace == true { cut.removeLast() }
    return cut + "…"
}
