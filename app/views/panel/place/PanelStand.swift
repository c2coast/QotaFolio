import CoreGraphics

/// Where the panel's window stands on the screen, and how high its slab of glass may be there.
///
/// The files of this folder are the rules of the open panel's window, as values: where it stands, and what a click or a key is to
/// it. `PanelMac` and `PanelDismissalMonitor`, in `app/views/panel/window/`, read the Mac, ask them and carry the answers out.
///
/// Every number here but the window's is the slab's. The slab is all anyone can see, and it is what has to stay on the screen; the
/// room the window carries around it for the glass's own shadow is clear, and hangs off the screen's edge quite happily.
nonisolated struct PanelStand: Equatable, Sendable {
    /// How high the slab may be: everything from `anchorGap` under the button to 8 points above the Dock or the screen's end, up to
    /// the panel's own ceiling, and past that ceiling where the row about hidden batteries stands above the list. It is never less
    /// than 160, even where the room is less. The window's top is fixed under the button and only the sides are kept on the screen,
    /// so a slab allowed more than the room would end below it.
    let slabHeight: Double
    /// The window's frame: the slab, `anchorGap` under the button and centred on it, kept clear of the screen's sides, and the
    /// shadow's room around it.
    let window: CGRect

    /// Takes three things. `button` is the batteries' button on the screen, or nil where the panel hangs from none and stands under
    /// the middle of the menu bar. `visible` is what the screen leaves the apps. `rowShows` says whether the row about hidden
    /// batteries shows. Both rectangles are in points, with the origin at the bottom left of the primary screen.
    init(under button: CGRect?, on visible: CGRect, rowShows: Bool) {
        let anchor = button ?? CGRect(x: visible.midX, y: visible.maxY, width: 1, height: 1)
        let shadow = PanelLayout.shadowRoom
        let slabTop = anchor.minY - PanelLayout.anchorGap
        slabHeight = PanelLayout.slabHeight(room: slabTop - (visible.minY + 8), underTheRow: rowShows)
        let slabX = min(
            max(anchor.midX - PanelLayout.width / 2, visible.minX + 8),
            visible.maxX - PanelLayout.width - 8
        )
        window = CGRect(x: slabX - shadow.side, y: slabTop - slabHeight - shadow.bottom,
                        width: PanelLayout.windowWidth, height: slabHeight + shadow.top + shadow.bottom)
    }
}
