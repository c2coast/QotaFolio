import Foundation

/// The Room: every Claude Code session that posts to the app, and every agent each one holds. The hub
/// hands it each post with the peer's process id and the time, tells it when a process ends, and asks
/// it for the text of `room`. It holds nothing on disk and reads no clock.
///
/// - One seat for each process. A new session id on the same process replaces the seat, which covers
///   `/clear` and a resume. A session lives in one seat.
/// - A whole post, protocol 2, says every agent its session has. Its rows become the seat's agents, and a row
///   it does not name leaves at once, unless that agent had ended. A row that does not read changes nothing:
///   the agent it names keeps the row held. A row with no `lines` keeps the lines held,
///   and when its `text` is not the count those lines came with, the hub's answer wants them.
/// - A post of protocol 1 says only the agents that changed. Each replaces its earlier row whole, except that
///   `lines` left out keeps the lines.
/// - A post from an older copy of the mod than the seat's, by `loaded`, changes nothing. A post that says no
///   `loaded` is older than one that says it.
/// - An ended agent leaves ten minutes after it ended: at the next post, or when the hub calls `leave(at:)` at
///   `nextLeave`. A seat leaves when its process ends.
/// - Each agent gets a number in launch order, never reused in the room. The main loop is `lead`.
/// - A teammate in a pane of its own posts from its own seat, which names its lead's session and its own
///   name. Its room is its lead's: its main loop fills the lead's entry for the teammate of that name,
///   and its agents print under that entry and draw their numbers from the lead's room.
public nonisolated struct Room: Sendable {
    private var seats: [Int32: Seat] = [:]
    /// The numbers given in each room, by the session id of the room's lead seat.
    private var numbers: [String: Numbers] = [:]
    /// How many times a seat changed in this Room: each change gives its seat the next revision.
    private var revisions = 0

    /// How long an ended agent stays: ten minutes.
    static let keep: Int64 = 600_000

    public init() {}

    /// Keeps what a session said, and says what the hub answers.
    public mutating func take(_ post: SessionPost, from pid: Int32, at now: Int64) -> Taken {
        let fresh = seats[pid]?.session.id != post.session.id
        if !fresh, let loaded = seats[pid]?.session.loaded, post.session.loaded ?? -1 < loaded { return Taken(older: true) }
        if fresh {
            seats = seats.filter { $0.value.session.id != post.session.id }
            seats[pid] = Seat(session: post.session, lastPost: now)
        }
        var want: [String] = []
        if post.whole { want = seats[pid]?.replace(with: post, at: now) ?? [] } else { seats[pid]?.merge(post, at: now) }
        touch(pid)
        _ = drop(at: now)
        number()
        return Taken(fresh: fresh, want: want)
    }

    /// Lets go of every agent that ended ten minutes or more before `now`. True when one left.
    @discardableResult
    public mutating func leave(at now: Int64) -> Bool {
        guard drop(at: now) else { return false }
        number()
        return true
    }

    /// When the next ended agent leaves, in milliseconds since 1970: ten minutes after it ended. Nil when no agent
    /// still here has ended. Kit reads no clock, so the hub calls `leave(at:)` then.
    public var nextLeave: Int64? {
        seats.values.lazy.flatMap(\.agents.values).compactMap { $0.status.ended ? $0.endedAt.map { $0 + Self.keep } : nil }.min()
    }

    private mutating func drop(at now: Int64) -> Bool {
        var dropped = false
        for (pid, seat) in seats where seat.agents.values.contains(where: { $0.gone(at: now) }) {
            seats[pid]?.agents = seat.agents.filter { !$0.value.gone(at: now) }
            touch(pid)
            dropped = true
        }
        return dropped
    }

    /// Marks a seat changed, so the deck of its room is made again.
    private mutating func touch(_ pid: Int32) {
        revisions += 1
        seats[pid]?.revision = revisions
    }

    /// The week of the plan that the session in this process's seat last said, or unknown when it holds no seat.
    public func week(of pid: Int32) -> SessionWeek {
        SessionWeek(seats[pid]?.session.limits)
    }

    public mutating func end(_ pid: Int32) {
        seats[pid] = nil
        number()
    }

    /// The rooms there are: each seat that leads one, with its panes, the most recently active first.
    func rooms(at now: Int64) -> [Block] {
        roots.map { block($0, at: now) }.sorted { ($0.lastPost, $0.session.id) > ($1.lastPost, $1.session.id) }
    }

    /// The room of the asker whose process and its ancestors are `ancestors`, nearest first: the room of
    /// the first seat among them. Nil when no seat is among them.
    func room(for ancestors: [Int32], at now: Int64) -> Block? {
        ancestors.lazy.compactMap { self.seats[$0] }.first.map { block(root(of: $0), at: now) }
    }

    // MARK: - Rooms and their numbers

    /// The seats that lead a room: those that name no lead, and panes whose lead has no seat.
    var roots: [Seat] {
        seats.values.filter { root(of: $0).session.id == $0.session.id }
    }

    private func root(of seat: Seat) -> Seat {
        guard let lead = seat.session.lead, let held = seats.values.first(where: { $0.session.id == lead }) else { return seat }
        return held
    }

    func panes(of root: Seat) -> [Seat] {
        seats.values.filter { $0.session.lead == root.session.id && $0.session.id != root.session.id }
            .sorted { $0.session.id < $1.session.id }
    }

    /// The lead's entry for the teammate a pane is.
    private func entry(in root: Seat, for pane: Seat) -> AgentSaid? {
        root.agents.values.filter { $0.kind == .pane && $0.name != nil && $0.name == pane.session.member }
            .min { $0.startedAt < $1.startedAt }
    }

    /// Every agent of a room that takes a number, by where it was said: the lead seat's agents, each
    /// pane's agents, and the main loop of a pane its lead holds no entry for.
    private func numbered(_ root: Seat) -> [(ref: AgentRef, startedAt: Int64)] {
        var out: [(ref: AgentRef, startedAt: Int64)] = root.agents.values.filter { $0.id != "main" }
            .map { (AgentRef(root.session.id, $0.id), $0.startedAt) }
        for pane in panes(of: root) {
            for agent in pane.agents.values where agent.id != "main" || entry(in: root, for: pane) == nil {
                out.append((AgentRef(pane.session.id, agent.id), agent.startedAt))
            }
        }
        return out.sorted { ($0.startedAt, $0.ref.session, $0.ref.agent) < ($1.startedAt, $1.ref.session, $1.ref.agent) }
    }

    /// Gives each new agent the room's next number, in launch order, and forgets the numbers of agents
    /// that left. A number is never given twice in one room.
    private mutating func number() {
        var kept: [String: Numbers] = [:]
        for root in roots {
            var given = numbers[root.session.id] ?? Numbers()
            let here = numbered(root)
            let refs = Set(here.map(\.ref))
            given.byAgent = given.byAgent.filter { refs.contains($0.key) }
            for (ref, _) in here where given.byAgent[ref] == nil {
                given.byAgent[ref] = given.next
                given.next += 1
            }
            kept[root.session.id] = given
        }
        numbers = kept
    }

    // MARK: - The block a room prints as

    func block(_ root: Seat, at now: Int64) -> Block {
        let given = numbers[root.session.id]?.byAgent ?? [:]
        var block = Block(session: root.session, lastPost: root.lastPost, root: AgentRef(root.session.id, "main"))
        let main = root.agents["main"] ?? .unheard(nil)
        block.add(Entry(key: block.root, number: nil, agent: main, home: root.session.id, parent: nil))
        for agent in root.agents.values where agent.id != "main" && !agent.gone(at: now) {
            let key = AgentRef(root.session.id, agent.id)
            block.add(Entry(key: key, number: given[key], agent: agent, home: root.session.id, parent: parent(agent, in: root)))
        }
        for pane in panes(of: root) {
            block.lastPost = max(block.lastPost, pane.lastPost)
            let own = pane.agents["main"]
            let joined: AgentRef
            if let lead = entry(in: root, for: pane) {
                joined = AgentRef(root.session.id, lead.id)
                if var entry = block.entries[joined], let own {
                    entry.agent.fill(from: own)
                    entry.home = pane.session.id
                    block.entries[joined] = entry
                }
            } else {
                joined = AgentRef(pane.session.id, "main")
                var agent = own ?? .unheard(pane.session.member)
                agent.name = pane.session.member ?? agent.name
                block.add(Entry(key: joined, number: given[joined], agent: agent, home: pane.session.id, parent: block.root))
            }
            block.alias[AgentRef(pane.session.id, "main")] = joined
            for agent in pane.agents.values where agent.id != "main" && !agent.gone(at: now) {
                let key = AgentRef(pane.session.id, agent.id)
                block.add(Entry(key: key, number: given[key], agent: agent, home: pane.session.id, parent: parent(agent, in: pane)))
            }
        }
        block.link()
        return block
    }

    /// The agent's parent as said in its seat. The main loop's own agents hang under it.
    private func parent(_ agent: AgentSaid, in seat: Seat) -> AgentRef {
        AgentRef(seat.session.id, agent.parent ?? "main")
    }
}

/// What the Room did with a post, which the hub answers with.
public nonisolated struct Taken: Sendable, Equatable {
    /// No seat was held for the post's session before it. Protocol 1 answers it, and the mod then posts every agent
    /// it holds, lines included.
    public var fresh: Bool
    /// The agents whose lines the seat lacks, in the post's order. Protocol 2 answers it, and the mod's next post
    /// carries their lines.
    public var want: [String]
    /// The post came from a copy of the mod older than the seat's, and changed nothing.
    public var older: Bool

    public init(fresh: Bool = false, want: [String] = [], older: Bool = false) {
        (self.fresh, self.want, self.older) = (fresh, want, older)
    }
}

/// What one process said: its session, and its agents by id.
nonisolated struct Seat: Sendable {
    var session: SessionSaid
    var agents: [String: AgentSaid] = [:]
    /// The count of changes to its lines that each agent's held lines came with, by id. None is 0.
    var counts: [String: Int] = [:]
    var lastPost: Int64
    /// The Room's count of changes when this seat last changed.
    var revision = 0

    /// Protocol 1: each agent said replaces its row, and keeps its lines when it says none.
    mutating func merge(_ post: SessionPost, at now: Int64) {
        session = post.session
        lastPost = now
        for var agent in post.agents {
            if agent.lines == nil { agent.lines = agents[agent.id]?.lines }
            agents[agent.id] = agent
        }
    }

    /// Protocol 2: the post's rows become the agents, beside each held agent that had ended and the post does not
    /// name, and each held agent whose row in the post did not read. Returns the ids whose lines the seat lacks, in
    /// the post's order.
    mutating func replace(with post: SessionPost, at now: Int64) -> [String] {
        let held = agents, heldCounts = counts
        session = post.session
        lastPost = now
        let unread = Set(post.refused.compactMap(\.id))
        agents = held.filter { $0.value.status.ended || unread.contains($0.key) }
        counts = heldCounts.filter { agents[$0.key] != nil }
        var want: [String] = []
        for var row in post.agents {
            let was = held[row.id]
            let had = was == nil ? nil : heldCounts[row.id]
            if row.lines == nil {
                row.lines = was?.lines
                counts[row.id] = had
                if row.text ?? 0 != had ?? 0 { want.append(row.id) }
            } else {
                counts[row.id] = row.text
            }
            if row.status.ended, row.endedAt == nil {
                row.endedAt = was.flatMap { $0.status.ended ? $0.endedAt : nil } ?? now
            }
            agents[row.id] = row
        }
        return want
    }
}

private nonisolated struct Numbers: Sendable {
    var next = 1
    var byAgent: [AgentRef: Int] = [:]
}

/// An agent, by the session that said it and its id there.
nonisolated struct AgentRef: Hashable, Sendable {
    let session: String
    let agent: String
    init(_ session: String, _ agent: String) {
        self.session = session
        self.agent = agent
    }
}

/// One agent of a room, as it prints.
nonisolated struct Entry: Sendable {
    let key: AgentRef
    /// Nil for the lead.
    let number: Int?
    var agent: AgentSaid
    /// The session whose ids its lines name.
    var home: String
    /// Its parent as said, before a pane's main loop is read as the lead's entry for it.
    var parent: AgentRef?
}

/// One room as it prints: its lead seat's session, and its agents as a tree.
nonisolated struct Block: Sendable {
    let session: SessionSaid
    var lastPost: Int64
    let root: AgentRef
    var entries: [AgentRef: Entry] = [:]
    /// A pane's main loop, by its own ref, is the lead's entry for it.
    var alias: [AgentRef: AgentRef] = [:]
    private(set) var children: [AgentRef: [AgentRef]] = [:]
    private(set) var parents: [AgentRef: AgentRef] = [:]

    init(session: SessionSaid, lastPost: Int64, root: AgentRef) {
        self.session = session
        self.lastPost = lastPost
        self.root = root
    }

    mutating func add(_ entry: Entry) { entries[entry.key] = entry }

    /// Hangs each entry under its parent, the lead when its parent is not in the room, in launch order.
    mutating func link() {
        children = [:]
        parents = [:]
        for entry in entries.values where entry.key != root {
            let up = entry.parent.map { alias[$0] ?? $0 }.flatMap { entries[$0] == nil ? nil : $0 } ?? root
            children[up, default: []].append(entry.key)
            parents[entry.key] = up
        }
        for (key, kids) in children {
            children[key] = kids.sorted {
                let a = entries[$0]!, b = entries[$1]!
                return (a.agent.startedAt, a.number ?? 0) < (b.agent.startedAt, b.number ?? 0)
            }
        }
    }

    /// The entry an id names in a session of this room.
    func entry(_ id: String, in session: String) -> Entry? {
        let ref = AgentRef(session, id)
        return entries[alias[ref] ?? ref]
    }

    /// The entries in print order, each with its depth: the lead first at depth 0.
    var tree: [(entry: Entry, depth: Int)] {
        var out: [(Entry, Int)] = []
        func walk(_ key: AgentRef, _ depth: Int) {
            guard let entry = entries[key] else { return }
            out.append((entry, depth))
            for kid in children[key] ?? [] { walk(kid, depth + 1) }
        }
        walk(root, 0)
        return out
    }

    func kids(of entry: Entry) -> [Entry] { (children[entry.key] ?? []).compactMap { entries[$0] } }

    func parent(of entry: Entry) -> Entry? { parents[entry.key].flatMap { entries[$0] } }
}

extension AgentSaid {
    func gone(at now: Int64) -> Bool {
        guard status.ended, let endedAt else { return false }
        return now - endedAt >= Room.keep
    }

    /// A main loop that has not posted yet.
    static func unheard(_ name: String?) -> AgentSaid {
        AgentSaid(id: "main", kind: .main, name: name, status: .unknown, startedAt: 0)
    }

    /// A pane's main loop fills the lead's entry for it with what only the pane knows. Until the pane's first
    /// request has come back, it knows no model, effort or context, and the entry keeps what the lead launched it with.
    mutating func fill(from own: AgentSaid) {
        model = own.model ?? model
        effort = own.effort ?? effort
        context = own.context ?? context
        doing = own.doing
        lines = own.lines
    }

    init(id: String, kind: Kind, name: String?, status: Status, startedAt: Int64) {
        self.init(
            id: id, kind: kind, parent: nil, name: name, description: nil, type: nil, model: nil, effort: nil,
            context: nil, status: status, doing: nil, startedAt: startedAt, endedAt: nil, failure: nil, text: nil, lines: nil)
    }
}
