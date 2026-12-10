// The host draws in a view that no window holds: a whole round of its calls puts no window of this process on
// screen, and this process cannot become the active app, so the owner's frontmost app keeps his keys. The test
// asks this process, not which app is frontmost: the owner works while the tests run, and his own switch of app
// would fail a test that compared the frontmost app before and after.
import AppKit
import CoreGraphics
import DeckHost
import Foundation
import Testing

@MainActor
@Suite("The Deck's host on screen")
struct ScreenTests {
    /// The windows this process has on screen, by their layer and bounds. WebKit makes a window of its own for a
    /// snapshot, off screen, so the list of every window is not the question: being on screen is.
    static func onScreen() -> [String] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return windows
            .filter { ($0[kCGWindowOwnerPID as String] as? Int32) == getpid() }
            .map { "layer \($0[kCGWindowLayer as String] ?? "?") bounds \($0[kCGWindowBounds as String] ?? "?")" }
    }

    @Test("A load, a show, a resize, a change of look and a picture put no window on screen and leave the active app alone")
    func nothingOnScreen() async throws {
        let me = NSRunningApplication.current
        #expect(Self.onScreen() == [])
        let host = try await Page.host(CGSize(width: 1180, height: 112))
        try await host.show(Shown.three)
        try await host.resize(to: CGSize(width: 760, height: 540))
        try await host.setLook(Look(.dark, lessMotion: true))
        _ = try await host.picture()
        #expect(Self.onScreen() == [])
        // The test runner may never become active, so no call of the host can take the owner's keys.
        #expect(me.activationPolicy == .prohibited)
        #expect(!me.isActive)
    }
}
