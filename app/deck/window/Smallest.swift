import CoreGraphics
import Foundation

/// The smallest sizes the Deck may have, which the Deck's page gives for the present count of cards.
///
/// They are not one rectangle. For twenty cards, one rectangle would refuse the wide strip that is the Deck's
/// default, though a strip gives every card room for its name. So the sizes form a staircase: a list of corners,
/// and a size is allowed when it holds at least one corner, both its width and its height.
public nonisolated struct Smallest: Equatable, Sendable {
    /// The corners that no other corner lies inside of, from the narrowest, which is the tallest, to the widest.
    public let corners: [CGSize]

    /// There is always a first corner, so there is always a smallest size.
    public init(_ first: CGSize, _ more: [CGSize] = []) {
        let all = [first] + more
        let kept = all.filter { c in
            !all.contains { $0 != c && $0.width <= c.width && $0.height <= c.height }
        }
        let unique = kept.reduce(into: [CGSize]()) { if !$0.contains($1) { $0.append($1) } }
        corners = unique.sorted { $0.width < $1.width }
    }

    /// Which axes a resize changes. The other axis stays as the drag found it.
    public struct Axes: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let width = Axes(rawValue: 1)
        public static let height = Axes(rawValue: 2)
    }

    public func allows(_ size: CGSize) -> Bool {
        corners.contains { size.width >= $0.width && size.height >= $0.height }
    }

    /// The allowed size of least area that holds `size`. Two of one area go to the narrower. A size that is allowed
    /// is its own answer.
    public func fitting(_ size: CGSize) -> CGSize {
        let holds = corners.map { CGSize(width: max(size.width, $0.width), height: max(size.height, $0.height)) }
        return holds.min { ($0.width * $0.height, $0.width) < ($1.width * $1.height, $1.width) } ?? size
    }

    /// The allowed size nearest to `size` that changes only the axes that are `free`: what a resize stops at when
    /// the person drags past the smallest. A size that is allowed is its own answer.
    public func clamped(_ size: CGSize, free: Axes) -> CGSize {
        if allows(size) { return size }
        let reached = corners.compactMap { c -> (size: CGSize, distance: Double)? in
            guard free.contains(.width) || c.width <= size.width, free.contains(.height) || c.height <= size.height else { return nil }
            let held = CGSize(width: free.contains(.width) ? max(size.width, c.width) : size.width,
                              height: free.contains(.height) ? max(size.height, c.height) : size.height)
            let dw = held.width - size.width, dh = held.height - size.height
            return (held, dw * dw + dh * dh)
        }
        guard let best = reached.min(by: { ($0.distance, $0.size.width) < ($1.distance, $1.size.width) }) else {
            return fitting(size)
        }
        return best.size
    }
}
