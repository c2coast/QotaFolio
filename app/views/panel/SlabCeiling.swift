import SwiftUI

/// How high the slab may be at this showing of the panel. The panel's window is sized by this number and all that the panel
/// shows stands under it, so neither can be higher than the other knows.
///
/// The function that puts the window on the screen, in `app/views/signin/mac/PanelMac.swift`, sets it from the room there,
/// before it sets the window, and nothing sets it again until the panel is next shown. `PanelRoot` holds the panel's
/// content under it. SwiftUI makes a window at least as high as its content, so content that asked for more would push the
/// window past the end of the screen and take the footer with it. The list scrolls inside this height, and shows an opened
/// card within it.
///
/// Until the first showing it is the panel's own ceiling, `PanelLayout.preferredMaxHeight`.
@MainActor @Observable public final class SlabCeiling {
    public private(set) var height = PanelLayout.preferredMaxHeight

    public init() {}

    /// Takes the room that the slab has on the screen, and gives back how high it may be there.
    public func fit(room: Double) -> Double {
        let fitted = PanelLayout.slabHeight(room: room)
        if fitted != height { height = fitted }
        return fitted
    }
}
