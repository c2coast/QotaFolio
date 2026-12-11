import Foundation
@testable import ITerm2
import Testing

/// A handle is one pane while the system calls two objects one. Numbers stand in for the tree's elements: Core
/// Foundation says two equal numbers are one.
@Suite("A pane's handle")
struct PaneHandleTests {
    @Test("two handles of one object are equal, and one key")
    func sameObject() {
        let a = PaneHandle(NSNumber(value: 41))
        let b = PaneHandle(NSNumber(value: 41))
        #expect(a == b)
        #expect([a: "one"][b] == "one")
        #expect(Set([a, b]).count == 1)
    }

    @Test("handles of two objects differ")
    func otherObject() {
        #expect(PaneHandle(NSNumber(value: 41)) != PaneHandle(NSNumber(value: 42)))
    }
}
