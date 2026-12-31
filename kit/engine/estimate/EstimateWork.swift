import Foundation

/// The runs that are the work of a kept estimate, each at the line it is of, and whether that work has ended.
///
/// - **The tree.** Every agent that the estimate's loop launched from its moment on, and every one that such an agent launched.
/// - **Where the work ends.** A launch within an hour of the last end so far is of the work, whether a line expects it or not. An
///   end is a launch's or that of what a message asked, so the hour does not run while an agent works. After a longer pause only a
///   launch that a line is still short of is of it, and a number that was not known closes at what began. Until an agent of some
///   line has begun nothing closes and the work has not ended, because a person may talk for a while before he says go: a launch
///   that fits a line then has its place. A message to an agent of the work is of it after any pause but the longest: after three
///   quiet days nothing is of the work any more, so that a night and a weekend do not end one and the next week does.
/// - **The word that it is over.** What the loop launches after it is not of the work, nor is what is asked of the work's agents
///   then, nor a turn of a pane that begins then.
/// - **Which line.** In the order they started, each goes to a line of the same model, effort and kind, whose agents the same
///   one launches, and of the same type where the line has one. A line that has a type comes first, then one below its lowest
///   number, then the layout's order. A line never holds more than its highest number.
struct EstimateWork: Sendable {
    let kept: KeptEstimate
    /// The loop that asked for it: a conversation, or an agent. What it launches from then on is the work.
    let loop: String
    /// When the loop said that the work was over. Nil when it did not.
    let overAt: Date?
    /// The pieces of each line, by its place, in the order they started.
    private(set) var ofLine: [[WorkPiece]]
    /// What the loop launched, or asked an agent of the work, and no line has: the estimate's own error.
    private(set) var inNoPart: [WorkPiece] = []
    /// What agents launched and no line has, and messages to agents that the loop had launched before the estimate.
    private(set) var nested: [WorkPiece] = [], older: [WorkPiece] = []
    /// What the loop launched after a pause and before the word, when no line was short of it. It is other work.
    private(set) var other: [WorkPiece] = []
    /// Whether the loop said so, or the runs do.
    private(set) var hasEnded = false
    /// Whether nothing that comes now is of it any more.
    private(set) var isLongOver = false
    /// Since when nothing runs. Nil while something does.
    private(set) var quietSince: Date?

    /// How many of each line took a place in it. One that was stopped takes none, because its work is often launched again, until
    /// it is written to and goes on.
    private var taken: [Int]
    /// The agents of lines that were stopped and went on, with how the last message to each stands.
    private var resumed: [String: WorkPiece.State] = [:]
    /// The agents of lines whose launch was stopped and that have no place.
    private var stopped: Set<String> = []
    /// The highest number of each line, which a pause closes.
    private var highest: [Int]
    /// The agents of the work, and the line of each that has one.
    private var agents: Set<String> = [], lineOf: [String: Int] = [:]

    /// How long after the last end so far a launch is of the work that no line is short of, and how long after it anything is.
    static let pause: TimeInterval = 3600, longest: TimeInterval = 3 * 86_400

    /// - `pieces`: from thirty days before the estimate until now.
    init(_ kept: KeptEstimate, by loop: String, among pieces: WorkPieces, overAt: Date?) {
        (self.kept, self.loop, self.overAt) = (kept, loop, overAt)
        ofLine = kept.lines.map { _ in [] }
        taken = kept.lines.map { _ in 0 }
        highest = kept.lines.map { $0.agents?.highest ?? 0 }

        /// The last end so far. An agent that runs has none yet.
        var until = kept.at
        func isPaused(_ moment: Date) -> Bool { moment.timeIntervalSince(until) > Self.pause }
        func isLongOver(_ moment: Date) -> Bool { moment.timeIntervalSince(until) > Self.longest }
        for piece in pieces.all where piece.startedAt >= kept.at {
            // What starts later still is no nearer to an end.
            if isLongOver(piece.startedAt) { break }
            let isLoops = piece.parent == loop
            if let overAt, piece.startedAt > overAt, isLoops || piece.isMessage || piece.kind == .pane { continue }
            let piece = overAt.map { pieces.cut(piece, at: $0) } ?? piece
            if piece.isMessage {
                if agents.contains(piece.agent) {
                    ask(piece)
                    until = max(until, piece.isOverAt)
                } else if isLoops, !isPaused(piece.startedAt), !other.contains(where: { $0.agent == piece.agent }) {
                    older.append(piece)
                }
                continue
            }
            guard isLoops || piece.parent.map(agents.contains) ?? false else { continue }
            let isLate = isLoops && isPaused(piece.startedAt)
            if isLate, hasBegun { close() }
            let line = line(for: piece, onlyShort: isLate && hasBegun)
            if isLate, line == nil {
                other.append(piece)
                continue
            }
            agents.insert(piece.agent)
            until = max(until, piece.isOverAt)
            if let line {
                lineOf[piece.agent] = line
                put(piece, line)
            } else if isLoops {
                inNoPart.append(piece)
            } else {
                nested.append(piece)
            }
        }

        let now = pieces.now
        if isPaused(now), hasBegun { close() }
        quietSince = all.contains { $0.state == .runs } ? nil : all.map(\.isOverAt).max() ?? kept.at
        // A session that does the work itself says so when it has ended, because its turns look like any others.
        let isDone = quietSince != nil && isPaused(now) && short.isEmpty && hasBegun
        hasEnded = overAt != nil || isDone
        self.isLongOver = quietSince != nil && isLongOver(now)
    }

    /// Whether an agent of some line has begun. One that no line has does not count: a look round is no start of the plan.
    private var hasBegun: Bool { ofLine.contains { !$0.isEmpty } }

    // MARK: - Which line

    private func line(for piece: WorkPiece, onlyShort: Bool) -> Int? {
        let launcher = piece.parent == loop ? nil : piece.parent
        return kept.lines.indices.filter { place in
            guard let agents = kept.lines[place].agents, agents.again == nil, agents.fits(piece) else { return false }
            // An agent whose launcher is of no line is of none either.
            guard launcher == nil ? agents.to == nil : agents.to != nil && agents.to == lineOf[launcher!] else { return false }
            return taken[place] < (onlyShort ? agents.lowest : highest[place])
        }.min { preference($0) < preference($1) }
    }

    private func preference(_ place: Int) -> (Int, Int, Int) {
        let agents = kept.lines[place].agents!
        return (agents.type == nil ? 1 : 0, taken[place] < agents.lowest ? 0 : 1, place)
    }

    private mutating func put(_ piece: WorkPiece, _ place: Int) {
        ofLine[place].append(piece)
        if piece.state != .stopped {
            taken[place] += 1
        } else if !piece.isMessage {
            stopped.insert(piece.agent)
        }
    }

    /// An agent that was stopped and is written to goes on with its launch's work, so it has its place again, unless another has it by now.
    private mutating func resume(_ agent: String, with message: WorkPiece) {
        if resumed[agent] != nil { resumed[agent] = message.state }
        guard message.state != .stopped, stopped.contains(agent), let line = lineOf[agent], taken[line] < kept.lines[line].agents!.highest else { return }
        stopped.remove(agent)
        taken[line] += 1
        resumed[agent] = message.state
    }

    /// A message to an agent of the work goes to the `again` line of that agent's line, else to what agents are asked later. It has a
    /// place also after a pause has closed the number, because a message is of the work however late.
    private mutating func ask(_ message: WorkPiece) {
        resume(message.agent, with: message)
        let line = lineOf[message.agent]
        let again = line.flatMap { line in kept.lines.indices.first { kept.lines[$0].agents?.again == line && taken[$0] < kept.lines[$0].agents!.highest } }
        if let again {
            put(message, again)
        } else if let later = kept.lines.firstIndex(where: { $0.who == .askedLater }) {
            ofLine[later].append(message)
        } else if message.parent == loop {
            inNoPart.append(message)
        } else {
            nested.append(message)
        }
    }

    /// A pause closes every number that was not known, at what began.
    private mutating func close() {
        for place in kept.lines.indices {
            if let agents = kept.lines[place].agents { highest[place] = min(highest[place], max(agents.lowest, taken[place])) }
        }
    }
}

extension EstimateWork {
    /// Every piece that is of the work or named beside it.
    var all: [WorkPiece] { ofLine.joined() + inNoPart + nested + older }

    /// Whether the loop launched any agent for it. Without one there is no work to hold it against.
    var hasLaunched: Bool { (ofLine.joined() + inNoPart).contains { !$0.isMessage && $0.parent == loop } }

    /// What the word that the work is over leaves out of it: what the loop launched after the word, and how many messages it sent to agents of the work, that would be of
    /// the work had the word not come. A pane is one piece with all its turns, so what it was asked is told by its turns.
    func leftOut(among pieces: WorkPieces) -> (launched: [WorkPiece], messages: Int) {
        guard let overAt else { return ([], 0) }
        let without = EstimateWork(kept, by: loop, among: pieces, overAt: nil), loops = (without.ofLine.joined() + without.inNoPart).filter { $0.parent == loop }
        let since = loops.filter { $0.startedAt > overAt }, panes = loops.filter { $0.kind == .pane && $0.startedAt <= overAt }
        return (since.filter { !$0.isMessage }, since.count(where: \.isMessage) + panes.reduce(0) { $0 + $1.turns.count { $0.opened == .message && $0.startedAt > overAt } })
    }

    /// How many of a line are still to come: the lowest and the highest number.
    func toCome(_ place: Int) -> ClosedRange<Int> {
        guard let agents = kept.lines[place].agents else { return 0...0 }
        return max(0, agents.lowest - taken[place])...max(0, highest[place] - taken[place])
    }

    /// How many of a line began, without those that were stopped and did not go on.
    func ran(_ place: Int) -> Int { taken[place] }

    /// How many of a line have ended, with those that were stopped, went on and have ended since.
    func ended(_ place: Int) -> Int { ofLine[place].count { $0.state == .ended || $0.state == .stopped && resumed[$0.agent] == .ended } }

    /// The lines whose lowest number has not begun.
    var short: [Int] { kept.lines.indices.filter { toCome($0).lowerBound > 0 } }

    /// Lines each two of which are alike. Which agent was of which is then known from the order they began alone.
    var alike: [[Int]] {
        var groups: [[Int]] = []
        for one in kept.lines.indices {
            for other in kept.lines.indices where one < other && isAlike(one, other) && !groups.contains(where: { $0.contains(one) && $0.contains(other) }) {
                groups.append(kept.lines.indices.filter { $0 > other && isAlike(one, $0) && isAlike(other, $0) }.reduce(into: [one, other]) { group, next in
                    if group.allSatisfy({ isAlike($0, next) }) { group.append(next) }
                })
            }
        }
        return groups
    }

    /// Whether both lines have some, and an agent in one would fit the other too: a line that names no type fits those of a line that
    /// does. A message goes by the line it is sent back to alone.
    private func isAlike(_ one: Int, _ other: Int) -> Bool {
        guard let a = kept.lines[one].agents, let b = kept.lines[other].agents, !ofLine[one].isEmpty, !ofLine[other].isEmpty, a.to == b.to, a.again == b.again else { return false }
        return a.again != nil || ofLine[one].contains(where: b.fits) || ofLine[other].contains(where: a.fits)
    }

    /// What pieces took, by the model that did it.
    static func took(_ pieces: some Sequence<WorkPiece>) -> [FanOut.Family: Double] {
        pieces.reduce(into: [:]) { $0[$1.family, default: 0] += $1.units }
    }
}

private extension KeptEstimate.Agents {
    /// Whether a launch is one of these, whoever launched it. What the line does not say fits any.
    func fits(_ piece: WorkPiece) -> Bool {
        kind == piece.kind && (family == nil || family == piece.family) && (effort == nil || effort == piece.effort) && (type == nil || type == piece.type)
    }
}
