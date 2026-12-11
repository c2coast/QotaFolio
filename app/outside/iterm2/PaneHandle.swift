import Foundation

/// A pane of iTerm2, named for as long as the pane lives: the object that iTerm2's accessibility tree gave for it.
///
/// It is a value that a rule can keep, compare and use as the key of a dictionary. Two handles are equal when the
/// system says they are one element, which holds across reads and across the two ways to find a pane: the focus
/// and a walk of a window. The object is opaque here. Only the reader of panes makes a handle, and only it opens
/// one. A handle that outlives its pane stays equal to itself and reads as nothing.
public nonisolated struct PaneHandle: Hashable, @unchecked Sendable {
    /// What the system's tree gave. The reader of panes knows its type.
    public let object: AnyObject

    public init(_ object: AnyObject) {
        self.object = object
    }

    public static func == (lhs: PaneHandle, rhs: PaneHandle) -> Bool {
        CFEqual(lhs.object, rhs.object)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(CFHash(object))
    }
}
