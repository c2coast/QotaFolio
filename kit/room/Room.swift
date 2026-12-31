import Foundation

/// The Room: every Claude Code session that posts to the app, and every agent each one holds. The hub
/// hands it each post with the peer's process id and the time, tells it when a process ends, and asks
/// it for the text of `room`. It holds nothing on disk and reads no clock.
///
/// - One seat for each process. A new session id on the same process replaces the seat. A session lives in one
///   seat. A post names its session's first id for as long as the process lives: Claude Code gives a session a new id
///   at a `/clear`, and tells the mod nothing.
/// - A post says every agent its session has, in the one protocol, 2, that the head of `Said.swift` says. Its rows
///   become the seat's agents, and a row it does not name leaves at once, unless that agent had ended. A row that
///   does not read changes nothing: the agent it names keeps the row held. A row with no `lines` keeps the lines
///   held, and when its `text` is neither 0 nor the count those lines came with, the hub's answer wants them. The hub answers
///   a post of protocol 1, `POST /v1/session`, with 410, and never hands it to the Room.
/// - A post from an older copy of the mod than the seat's, by `loaded`, changes nothing, and its runs are handed back
///   all the same. A post that says no `loaded` is older than one that says it.
/// - An ended agent leaves ten minutes after it ended: at the next post, or when the hub calls `leave(at:)` at
///   `nextLeave`. A seat leaves when its process ends.
/// - Each agent gets a number in launch order, never reused in the room. The main loop is `lead`.
/// - A post that says costs says what it spent since the seat's post before it, in `Taken.spent`, by the rule at the
///   head of `RoomSpent.swift`. A post that says turns in `work` hands back its runs there too, by the rule at the head
///   of `RoomRuns.swift`.
/// - A teammate in a pane of its own posts from its own seat, which names its id in its team. Its lead is the seat
///   whose post has a row of kind `pane` with that id, and its room is its lead's: its main loop fills the lead's entry for it, and
///   its agents print under that entry and draw their numbers from the lead's room. A teammate that no seat's post
///   names leads a room of its own.
public nonisolated struct Room: Sendable {
    private var seats: [Int32: Seat] = [:]
    /// The numbers given in each room, by the session id of the room's lead seat.
    private var numbers: [String: Numbers] = [:]
    /// How many times a seat changed in this Room: each change gives its seat the next revision.
    private var revisions = 0

    /// How long an ended agent stays: ten minutes.
    static let keep: Int64 = 600_000

    public init() {}

    /// Keeps what a session said, and says what the hub answers and what the post spent.
    public mutating func take(_ post: SessionPost, from pid: Int32, at now: Int64) -> Taken {
        let fresh = seats[pid]?.session.id != post.session.id
        let runs = runs(of: post, at: now)
        if !fresh, let loaded = seats[pid]?.session.loaded, post.session.loaded ?? -1 < loaded {
            return Taken(older: true, work: post.work != nil, spent: runs.isEmpty ? nil : Spent(of: post.session, at: now, runs: runs))
        }
        let before = fresh ? nil : seats[pid]
        if fresh {
            seats = seats.filter { $0.value.session.id != post.session.id }
            seats[pid] = Seat(session: post.session, lastPost: now)
        }
        let want = seats[pid]?.replace(with: post, at: now) ?? []
        let spent = seats[pid]?.spend(post, runs: runs, since: before, at: now)
        touch(pid)
        _ = drop(at: now)
        number()
        return Taken(want: want, work: post.work != nil, spent: spent)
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

    func seat(of pid: Int32) -> Seat? { seats[pid] }

    /// The week of the plan that the session in this process's seat last said, or unknown when it holds no seat.
    public func week(of pid: Int32) -> SessionWeek {
        SessionWeek(seats[pid]?.session.limits)
    }

    /// The week of each session in the Room that leads a room, as its last post said. A teammate's pane runs on its
    /// lead's plan, so it adds none. The Health list reads it for the sessions at work on an account QotaFolio cannot see.
    public var weeks: [SessionWeek] {
        roots.map { SessionWeek($0.session.limits) }
    }

    /// The Claude Code process that leads the room of this process's seat: the seat's own, or its lead's when it is a
    /// teammate in a pane of its own. Nil when it holds no seat, or the kernel gave no start for that process.
    public func lead(of pid: Int32) -> ProcessStamp? {
        seats[pid].flatMap { root(of: $0).session.process }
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

    /// The seats that lead a room: every seat that is no other seat's pane.
    var roots: [Seat] {
        seats.values.filter { root(of: $0).session.id == $0.session.id }
    }

    /// The seat that leads the room of this one: its lead's when it is a teammate's pane, else itself.
    func root(of seat: Seat) -> Seat {
        seats.values.first { isPane(seat, of: $0) } ?? seat
    }

    func panes(of root: Seat) -> [Seat] {
        seats.values.filter { isPane($0, of: root) }.sorted { $0.session.id < $1.session.id }
    }

    /// Whether a seat is a teammate in a pane of its own whose id in its team the lead seat's post names as a pane.
    private func isPane(_ seat: Seat, of lead: Seat) -> Bool {
        guard let teammate = seat.session.teammate, seat.session.id != lead.session.id else { return false }
        return lead.agents[teammate]?.kind == .pane
    }

    /// Every agent of a room that takes a number, by where it was said: the lead seat's agents, a pane's own main loop
    /// among them by its lead's entry for it, and each pane's agents.
    private func numbered(_ root: Seat) -> [(ref: AgentRef, startedAt: Int64)] {
        var out: [(ref: AgentRef, startedAt: Int64)] = root.agents.values.filter { $0.id != "main" }
            .map { (AgentRef(root.session.id, $0.id), $0.startedAt) }
        for pane in panes(of: root) {
            for agent in pane.agents.values where agent.id != "main" {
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
        let main = root.agents["main"] ?? .unheard
        block.add(Entry(key: block.root, number: nil, agent: main, home: root.session.id, parent: nil))
        for agent in root.agents.values where agent.id != "main" && !agent.gone(at: now) {
            let key = AgentRef(root.session.id, agent.id)
            block.add(Entry(key: key, number: given[key], agent: agent, home: root.session.id, parent: parent(agent, in: root)))
        }
        for pane in panes(of: root) {
            guard let teammate = pane.session.teammate else { continue }
            block.lastPost = max(block.lastPost, pane.lastPost)
            let joined = AgentRef(root.session.id, teammate)
            if var entry = block.entries[joined], let own = pane.agents["main"] {
                entry.agent.fill(from: own)
                entry.home = pane.session.id
                block.entries[joined] = entry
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

/// What the Room did with a post, which the hub answers with, and what the post spent, which the hub hands its host.
public nonisolated struct Taken: Sendable, Equatable {
    /// The agents whose lines the seat lacks, in the post's order. The mod's next post carries their lines.
    public var want: [String]
    /// The post came from a copy of the mod older than the seat's, and changed nothing.
    public var older: Bool
    /// The post carried `work`, so the answer says that this app takes it.
    public var work: Bool
    /// What the post spent since the seat's post before it, and the runs it says. Nil when it spent nothing and says no
    /// run. An older copy's post has its runs alone.
    public var spent: Spent?

    public init(want: [String] = [], older: Bool = false, work: Bool = false, spent: Spent? = nil) {
        (self.want, self.older, self.work, self.spent) = (want, older, work, spent)
    }
}

/// What one process said: its session, and its agents by id.
nonisolated struct Seat: Sendable {
    var session: SessionSaid
    var agents: [String: AgentSaid] = [:]
    /// The count of changes to its lines that each agent's held lines came with, by id. None is 0.
    var counts: [String: Int] = [:]
    var lastPost: Int64
    /// The cost each agent last said in the present conversation, kept after its row leaves, and what each turn of a
    /// workflow's agent had cost, by the turn's id: `RoomSpent.swift` reads it.
    var costs: [String: Double] = [:]
    /// When that memory began: the seat's first post of the present conversation. Set with `costs`.
    var costsSince: Int64 = 0
    /// The conversation in which this seat's posts first named each teammate's pane, by the pane's id: it launched it. A
    /// `/clear` gives the lead another conversation, and the pane lives on.
    var launchedPanes: [String: String] = [:]
    /// The Room's count of changes when this seat last changed.
    var revision = 0

    /// The post's rows become the agents, beside each held agent that had ended and the post does not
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
                if let text = row.text, text != 0, text != had ?? 0 { want.append(row.id) }
            } else {
                counts[row.id] = row.text
            }
            if row.status.ended, row.endedAt == nil {
                row.endedAt = was.flatMap { $0.status.ended ? $0.endedAt : nil } ?? now
            }
            agents[row.id] = row
            if row.kind == .pane, launchedPanes[row.id] == nil { launchedPanes[row.id] = session.conversation }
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
    static let unheard = AgentSaid(
        id: "main", kind: .main, parent: nil, name: nil, description: nil, type: nil, model: nil, effort: nil, context: nil,
        status: .unknown, doing: nil, startedAt: 0, endedAt: nil, failure: nil, text: nil, lines: nil)

    /// A pane's main loop fills the lead's entry for it with what only the pane knows. Until the pane's first
    /// request has come back, it knows no model, effort or context, and the entry keeps what the lead launched it with.
    mutating func fill(from own: AgentSaid) {
        model = own.model ?? model
        effort = own.effort ?? effort
        context = own.context ?? context
        doing = own.doing
        lines = own.lines
    }
}
