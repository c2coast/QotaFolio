import ApplicationServices
import CoreGraphics
import Foundation
import ITerm2

/// The reader of panes: iTerm2's panes from its accessibility tree.
///
/// It reads and never acts. A pane is a text area of iTerm2's tree, and a split is two text areas found the same
/// way, so nothing here knows a split from a window with one pane. The focused element of iTerm2 is the focused
/// pane's text area. A tab that is not selected is not in the tree, so a pane in it reads as `gone`.
///
/// Every read answers as a `PaneAnswer`. The Accessibility errors tell the two misses apart: an invalid element, a
/// missing value and an unsupported attribute are `gone`, because iTerm2 answered. `cannotComplete`, which a call
/// that waited out its timeout gets, and every other error are `unanswered`, because nothing is known.
///
/// It keeps no state, so it is a value and can be read from any actor. A call waits on iTerm2 for a quarter of a
/// second at most, and iTerm2 answers on its own main thread, so a caller reads off the main actor and at a slow
/// look, four times a second at most.
public nonisolated struct LivePanes: PaneSource {
    public init() {}

    public func focusedPane(processID: pid_t) -> PaneAnswer<PaneHandle> {
        guard PaneAccess.isAllowed else { return .gone }
        return Element(processID: processID).element(kAXFocusedUIElementAttribute).flatMap { focused in
            focused.role.flatMap { $0 == kAXTextAreaRole ? .found(focused.handle) : .gone }
        }
    }

    /// The pane's bounds alone, which cost less than a whole read. The Deck follows a drag of the window through the
    /// window list and does not call it; `tools/panes --time` times it.
    public func bounds(of pane: PaneHandle) -> PaneAnswer<CGRect> {
        Element(pane)?.frame ?? .gone
    }

    public func read(_ pane: PaneHandle) -> PaneAnswer<Pane> {
        guard let area = Element(pane) else { return .gone }
        do {
            return .found(try Self.read(area))
        } catch PaneMiss.gone {
            return .gone
        } catch {
            return .unanswered
        }
    }

    /// The pane, or the first miss of the reads that make it: a pane with no window is in a tab that is not
    /// selected, and a cell with no size is not on screen.
    private static func read(_ area: Element) throws -> Pane {
        let frame = try area.frame.get()
        guard frame.width > 0, frame.height > 0 else { throw PaneMiss.gone }
        _ = try area.element(kAXWindowAttribute).get()
        let origin = try area.bounds(ofCharacterAt: 0).get()
        guard origin.width > 0, origin.height > 0 else { throw PaneMiss.gone }
        let text = try area.text.get()
        let rows = Int(frame.height / origin.height)
        // The grid starts one margin in from the area, on the left and on the right.
        let columns = Int((frame.width - 2 * (origin.minX - frame.minX)) / origin.width)

        // The first visible row is the first of the text when that is drawn at the top, as in a pane with no
        // scrollback above it. Otherwise iTerm2 is asked which row is at the top. When it says that there is none,
        // the pane has bounds and a first cell and no lines.
        var start = 0
        var first = origin
        if abs(origin.minY - frame.minY) > origin.height / 2 || PaneRows.hardLineCount(in: text) > rows {
            do {
                let top = try area.offset(atPoint: CGPoint(x: frame.minX + 2, y: frame.minY + origin.height / 2)).get()
                start = try area.start(ofRow: try area.row(containing: top).get()).get()
                first = try area.bounds(ofCharacterAt: start).get()
            } catch PaneMiss.gone {
                return Pane(bounds: frame, firstCell: origin, lines: [])
            }
        }
        let isAtTop = abs(first.minY - frame.minY) <= first.height / 2
        let lines = isAtTop ? PaneRows.lines(in: text, from: start, rows: rows, columns: columns) : []
        return Pane(bounds: frame, firstCell: first, lines: lines)
    }

    /// One window of iTerm2 and the panes in it, for a tool that lists them. A window of no pane has an empty list.
    public struct Window: Sendable {
        public let frame: CGRect
        public let panes: [PaneHandle]
    }

    /// The windows of iTerm2's process that the tree lists, each with its panes in the tree's order.
    public func windows(processID: pid_t) -> [Window] {
        guard PaneAccess.isAllowed else { return [] }
        return Element(processID: processID).elements(kAXWindowsAttribute).compactMap { window in
            guard let frame = window.frame.found else { return nil }
            var found: [PaneHandle] = []
            Self.collectTextAreas(in: window, depth: 0, into: &found)
            return Window(frame: frame, panes: found)
        }
    }

    private static func collectTextAreas(in element: Element, depth: Int, into found: inout [PaneHandle]) {
        if element.role.found == kAXTextAreaRole {
            found.append(element.handle)
        } else if depth < 12 {
            for child in element.elements(kAXChildrenAttribute) {
                collectTextAreas(in: child, depth: depth + 1, into: &found)
            }
        }
    }
}
