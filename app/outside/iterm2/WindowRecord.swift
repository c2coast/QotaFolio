import CoreGraphics
import Foundation

/// One record of the system's window list, as the rules read it.
///
/// `bounds` is what the window server gives: points, with the origin at the top left of the primary screen and y
/// growing down. The app's frames have their origin at the bottom left and y growing up, so `cocoaFrame` turns one
/// into the other with the primary screen's height. That flip is the one place the two meet.
public nonisolated struct WindowRecord: Equatable, Sendable {
    public let number: WindowNumber
    /// The process that owns the window.
    public let owner: pid_t
    /// 0 is an ordinary window. A panel, a menu and iTerm2's hotkey window sit on higher layers.
    public let layer: Int
    public let bounds: CGRect
    public let alpha: Double
    public let isOnScreen: Bool
    /// The place in the list of windows that are on screen, counted from the front: 0 is the frontmost window of
    /// any app. The rules compare orders and never read the position of a record in an array.
    public let order: Int

    public init(number: WindowNumber, owner: pid_t, layer: Int, bounds: CGRect, alpha: Double = 1, isOnScreen: Bool, order: Int) {
        self.number = number
        self.owner = owner
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
        self.isOnScreen = isOnScreen
        self.order = order
    }

    /// The window's frame with its origin at the bottom left of the primary screen, which is `primaryHeight` tall.
    public func cocoaFrame(primaryHeight: Double) -> CGRect {
        CGRect(x: bounds.minX, y: primaryHeight - bounds.minY - bounds.height, width: bounds.width, height: bounds.height)
    }
}
