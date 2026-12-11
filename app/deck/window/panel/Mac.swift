// What a Deck reads of the Mac, and the one thing it does to the screen: order its panel in or out. A test gives the
// Deck a Mac of its own, written by hand, so that it reads a window list and a clock it is given and never puts the
// panel on screen.
import AppKit
import DeckHost
import DeckWindow
import Foundation
import ITerm2

/// Where the panel is among the windows: out, or in at a level.
public enum Order: Equatable, Sendable {
    case out
    case at(DeckLevel)
}

@MainActor
struct Mac {
    /// The time since a start the Deck counts from.
    var now: () -> Duration
    /// The windows on screen, from the front.
    var windows: () -> [WindowRecord]
    var itermIsActive: () -> Bool
    /// Whether the left mouse button is down now.
    var mouseIsDown: () -> Bool
    /// The mouse on the screen, in points, with the origin at the bottom left of the primary screen.
    var mouse: () -> CGPoint
    /// The primary screen's height, which turns the window list's bounds into frames.
    var primaryHeight: () -> Double
    /// The visible frame of the screen that holds most of a frame: the screen less its menu bar and Dock.
    var visibleFrame: (CGRect) -> CGRect
    /// The Mac's appearance and its settings for more contrast, less motion and less transparency.
    var look: () -> Look
    /// Puts the panel in or out. Every order in is relative to the iTerm2 window, so the Deck never comes forward by
    /// itself and never takes the keyboard.
    var order: (Panel, Order, WindowNumber) -> Void

    static var live: Mac {
        let start = ContinuousClock.now
        return Mac(
            now: { ContinuousClock.now - start },
            windows: WindowReader.onScreen,
            itermIsActive: { ITerm2Identity.isITerm2(NSWorkspace.shared.frontmostApplication?.bundleIdentifier) },
            mouseIsDown: { NSEvent.pressedMouseButtons & 1 != 0 },
            mouse: { NSEvent.mouseLocation },
            primaryHeight: { Double(NSScreen.screens.first?.frame.height ?? 0) },
            visibleFrame: { frame in
                let most = NSScreen.screens.max { a, b in
                    area(a.frame.intersection(frame)) < area(b.frame.intersection(frame))
                }
                return (most ?? NSScreen.main)?.visibleFrame ?? frame
            },
            look: {
                let workspace = NSWorkspace.shared
                let dark = NSApplication.shared.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return Look(
                    dark ? .dark : .light,
                    moreContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
                    lessMotion: workspace.accessibilityDisplayShouldReduceMotion,
                    lessTransparency: workspace.accessibilityDisplayShouldReduceTransparency)
            },
            order: { panel, order, window in
                switch order {
                case .out:
                    panel.orderOut(nil)
                case .at(let level):
                    panel.level = level == .floating ? .floating : .normal
                    panel.order(.above, relativeTo: Int(window.rawValue))
                }
            })
    }
}

private func area(_ rect: CGRect) -> Double {
    rect.isNull ? 0 : rect.width * rect.height
}
