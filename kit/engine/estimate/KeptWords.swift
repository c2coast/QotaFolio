import Foundation

/// How a text calls the parts of a kept estimate. It holds none of the layout's words, so a part has a number and who works in
/// it, "7 Opus agents at high". With the layout it was made from handed in again, a part has its id as well.
///
/// The numbers are those that the estimate printed: the largest part first, by what was said of each, on the account that is
/// shown, and those with no figure last.
struct KeptWords {
    let kept: KeptEstimate
    /// The lines of the layout, when it is the one that this estimate was made from.
    let lines: [Takeoff.Line]?
    /// The places of the parts in the order they are listed.
    let order: [Int]

    /// Nil when no layout was handed in, or another one.
    let name: String?
    /// Whether one was handed in that is not this estimate's.
    let isAnother: Bool

    init(_ kept: KeptEstimate, _ layout: Takeoff?, on share: ShareOfAccount) {
        self.kept = kept
        let isOwn = layout.map(kept.isOf) ?? false
        (lines, name, isAnother) = (isOwn ? layout!.lines : nil, isOwn ? Takeoff.printed(layout!.name) : nil, layout != nil && !isOwn)
        let percents = kept.lines.map { $0.likely.flatMap { share.percent($0, of: .week) } ?? -1 }
        order = kept.lines.indices.sorted { (percents[$1], $0) < (percents[$0], $1) }
    }

    func number(_ place: Int) -> Int { order.firstIndex(of: place)! + 1 }

    /// "builders, 7 Opus agents at high", or without the layout "7 Opus agents at high".
    func label(_ place: Int) -> String {
        switch kept.lines[place].who {
        case .agents(let agents):
            if let lines, let line = lines[place].agents { return (lines[place].does == nil ? "" : lines[place].id.said + ", ") + line.who }
            return Takeoff.Agents.who(agents.lowest, agents.highest, agents.family, agents.effort, agents.kind, messagesTo: agents.again.map { "part \(number($0))" })
                + (agents.type.map { " of type \(Takeoff.printed($0, most: 40))" } ?? "")
        case .ownWork: return lines.map { $0[place].id.said + ", this session" } ?? "This session's own work"
        case .ownTurns: return "This session's own turns"
        case .askedLater: return "What agents are asked later"
        }
    }

    /// "part 3", "parts 3 and 4".
    func numbered(_ places: [Int]) -> String {
        let numbers = places.map(number).sorted().map(String.init)
        return (numbers.count == 1 ? "part " : "parts ") + FitText.list(numbers)
    }

    /// The ids in quotation marks, or without the layout the numbers: for a text whose rows bear no numbers when they bear ids.
    func called(_ places: [Int]) -> String {
        guard let lines else { return numbered(places) }
        return FitText.list(order.filter(places.contains).map { place in
            switch kept.lines[place].who {
            case .agents, .ownWork: "\"\(lines[place].id.said)\""
            case .ownTurns: "this session's own turns"
            case .askedLater: "what agents are asked later"
            }
        })
    }

    // MARK: - Agents that no line has

    /// "1 Haiku agent at low, of type Explore", for each model, effort and type.
    static func who(_ pieces: [WorkPiece]) -> String {
        struct Like: Hashable { let family: FanOut.Family, effort: FanOut.Effort?, type: String?, kind: Takeoff.Kind }
        var counts: [(like: Like, count: Int)] = []
        for piece in pieces {
            let like = Like(family: piece.family, effort: piece.effort, type: piece.type, kind: piece.kind)
            if let at = counts.firstIndex(where: { $0.like == like }) { counts[at].count += 1 } else { counts.append((like, 1)) }
        }
        return FitText.list(counts.map { like, count in
            "\(count) \(like.family.name) \(like.kind == .pane ? "pane" : "agent")\(count == 1 ? "" : "s")" + (like.effort.map { " at \($0.rawValue)" } ?? "")
                + (like.type.map { ", of type \(Takeoff.printed($0, most: 40))" } ?? "")
        })
    }

    static func messages(_ count: Int) -> String { EstimateNumbers.many(count, "message") }
}

private extension KeptEstimate {
    /// Whether this estimate can have been made from a layout: the same lines at the same places, as far as they were kept.
    func isOf(_ takeoff: Takeoff) -> Bool {
        let own = lines.filter { $0.who != .ownTurns && $0.who != .askedLater }
        guard own.count == takeoff.lines.count else { return false }
        return zip(own, takeoff.lines).allSatisfy { kept, line in
            guard kept.size == line.size else { return false }
            switch (kept.who, line.work) {
            case (.ownWork, .session): return true
            case (.agents(let a), .agents(let b)):
                func place(_ id: LineID?) -> Int? { id.flatMap { id in takeoff.lines.firstIndex { $0.id == id } } }
                return (b.model == nil || a.family == b.model) && (b.effort == nil || a.effort == b.effort) && a.kind == b.kind && (a.type == nil || a.type == b.type)
                    && a.lowest == b.count.lowest && a.highest == b.count.highest && a.to == place(b.to) && a.again == place(b.again)
            default: return false
            }
        }
    }
}
