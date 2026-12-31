import Kit

/// Where a person sends an account in the order he sees.
nonisolated enum AccountWay: Hashable, Sendable {
    case toTop
    case up
    case down
    /// The gap that a carried card is let go over: 0 is before the first account, and the count is after the last.
    case toGap(Int)
}

/// One account's move, worked out and not yet written. The panel shows some of the accounts and Settings shows them all, so a
/// move is made among those the place shows, and an account that the place does not show keeps its place in the list.
///
/// `AccountPresses.move` works one out and `AccountPresses.write` writes it. They are two calls because the panel puts the
/// write inside a motion of its own.
nonisolated struct AccountMove: Equatable, Sendable {
    /// Every account of the list, in its new order.
    let order: [AccountID]
    /// The account's new position among those the place shows, counted from 1, and how many those are.
    let position: Int
    let count: Int

    /// Nil when the account would stay where it is, and when the place does not show it.
    ///
    /// - Parameters:
    ///   - shown: the accounts that the place shows, in the list's order.
    ///   - all: every account of the list, in its order.
    init?(_ id: AccountID, _ way: AccountWay, among shown: [AccountID], of all: [AccountID]) {
        guard let from = shown.firstIndex(of: id) else { return nil }
        let gap = switch way {
        case .toTop: 0
        case .up: from - 1
        // Past the account below it, which is after the gap that it leaves itself.
        case .down: from + 2
        case .toGap(let gap): gap
        }
        let moved = reorderedIDs(shown, moving: id, toGap: gap)
        guard moved != shown, let to = moved.firstIndex(of: id) else { return nil }

        let isShown = Set(shown)
        var next = moved.makeIterator()
        order = all.map { isShown.contains($0) ? next.next() ?? $0 : $0 }
        position = to + 1
        count = shown.count
    }
}
