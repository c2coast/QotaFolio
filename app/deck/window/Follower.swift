import CoreGraphics
import Foundation

/// How the Deck follows its iTerm2 window, as three states and a clock it is given.
///
/// Nothing tells an app that another app's window moved, so the Deck looks. A look at one window costs 0.07 ms, but
/// a look at every frame, all the time, costs about 3 percent of a core at 60 Hz. So:
///
/// - While no Deck shows, nothing looks: `Rate.off`.
/// - While a Deck shows and nothing moves, a look four times a second: `Rate.slow`.
/// - While something moves, a look on every frame: `Rate.frame`. It starts on a left mouse-down inside the window,
///   grown by a reach so that its edges count, on a notice from the system, and when a slow look finds the window
///   somewhere else. It stops when the window's frame has held for 100 ms with the mouse up.
///
/// While the owner drags the Deck itself the follower stands still, `Rate.off`, because the mouse moves the Deck.
/// When that ends the next look sets the Deck's frame from its new place.
///
/// The follower takes the time as a `Duration` since any start the caller counts from, and never reads one. The
/// caller drives the loop: it asks `rate` after each event, and looks at the rate it says. A look is `read`.
public nonisolated struct Follower: Equatable, Sendable {
    public enum Rate: Equatable, Sendable {
        case off, slow, frame
    }

    /// What a look found, set against what the look before it found.
    public enum Change: Equatable, Sendable {
        /// The window is where it was. The Deck's frame stays.
        case none
        /// The window is here now, which the Deck's frame follows. The first look after the Deck shows says this too.
        case moved(CGRect)
        /// The window is not on the screen's list now, so the Deck is ordered out.
        case gone
    }

    public static let slowInterval: Duration = .milliseconds(250)
    public static let settle: Duration = .milliseconds(100)
    /// How far outside the window's frame a mouse-down still counts as in it, so that its edges count.
    public static let reach: Double = 8

    private enum Phase: Equatable {
        case hidden
        case watching
        /// `quietSince`: the last time the frame changed or the mouse was down, or the time the movement began.
        case moving(quietSince: Duration)
        case standing
    }

    private enum Sighting: Equatable {
        case unread
        case gone
        case at(CGRect)
    }

    private var phase = Phase.hidden
    private var sighting = Sighting.unread

    public init() {}

    public var rate: Rate {
        switch phase {
        case .hidden, .standing: .off
        case .watching: .slow
        case .moving: .frame
        }
    }

    /// The Deck shows, or no Deck shows. The first look after it shows reports the window's frame.
    public mutating func deck(shown: Bool) {
        if shown, phase == .hidden { phase = .watching; sighting = .unread }
        if !shown { phase = .hidden; sighting = .unread }
    }

    /// The owner starts to drag the Deck, or lets it go.
    public mutating func ownerDrag(_ dragging: Bool) {
        if dragging, phase != .hidden { phase = .standing }
        if !dragging, phase == .standing { phase = .watching; sighting = .unread }
    }

    /// A left mouse-down, anywhere, as a global monitor hears it.
    public mutating func mouseDown(at point: CGPoint, now: Duration) {
        guard case let .at(frame) = sighting, phase == .watching || isMoving else { return }
        if frame.insetBy(dx: -Self.reach, dy: -Self.reach).contains(point) { phase = .moving(quietSince: now) }
    }

    /// A notice from the system: an app was activated or hid, a Space changed, the screens changed.
    public mutating func notice(now: Duration) {
        if phase == .watching || isMoving { phase = .moving(quietSince: now) }
    }

    /// A look at the window: its frame, or nil when it is not on screen, and whether the mouse is down.
    public mutating func read(_ frame: CGRect?, mouseDown: Bool, now: Duration) -> Change {
        guard phase == .watching || isMoving else { return .none }
        let seen = frame.map(Sighting.at) ?? .gone
        let first = sighting == .unread
        let changed = seen != sighting
        sighting = seen
        if changed, !first { phase = .moving(quietSince: now) }
        if case let .moving(since) = phase {
            if mouseDown { phase = .moving(quietSince: now) }
            else if !changed, now - since >= Self.settle { phase = .watching }
        }
        guard changed else { return .none }
        if let frame { return .moved(frame) }
        return .gone
    }

    private var isMoving: Bool {
        if case .moving = phase { true } else { false }
    }
}
