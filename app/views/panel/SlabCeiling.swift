import SwiftUI

/// How high the slab may be at this showing of the panel. The panel's window is made for this height, and the panel's content
/// is held to it, so the two agree.
///
/// The function that puts the window on the screen, in `app/views/signin/mac/PanelMac.swift`, sets it from the room there,
/// before it sets the window, and nothing sets it again until the panel is next shown. `PanelRoot` holds the content under it.
/// SwiftUI makes a window at least as high as its content, so content that asked for more would make the window higher than
/// the room, and part of the panel would be off the screen.
///
/// The list also has a ceiling of its own, `PanelLayout.preferredMaxHeight`, and that is this height until the first showing.
/// The row about hidden batteries stands above the list and adds its height to it, so a panel that is shown with the row may
/// have all of the room. A row that comes while the panel is open finds a window made without it, and takes its height from the
/// list until the panel is next shown.
@MainActor @Observable public final class SlabCeiling {
    public private(set) var height = PanelLayout.preferredMaxHeight

    public init() {}

    /// Takes the room that the slab has on the screen and whether the row about hidden batteries shows, and gives back how high
    /// the slab may be there.
    public func fit(room: Double, underTheRow rowShows: Bool) -> Double {
        height = PanelLayout.slabHeight(room: room, underTheRow: rowShows)
        return height
    }
}
