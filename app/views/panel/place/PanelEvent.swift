/// A click or a key that QotaFolio gets while its panel is open, and what it is to the panel. `PanelDismissalMonitor` has each
/// before the window it is for does, and asks here.
///
/// A click in another app never comes here. It reaches its own window whatever the panel does, and the monitor hears of it by
/// another watch.
nonisolated enum PanelEvent: Equatable, Sendable {
    /// A press of any button of the mouse.
    case click
    /// A key, by the code of its place on the keyboard. A modifier key held with it changes nothing here.
    case key(code: UInt16)

    /// Where the event is, by the window it is for.
    enum Place: Equatable, Sendable {
        /// The panel, or a window that hangs from it.
        case panel
        /// The batteries' button.
        case batteries
        /// The batteries' window beside the button, another window of QotaFolio, or none.
        case elsewhere
    }

    /// What the panel is told.
    enum Told: Equatable, Sendable {
        case escape
        case clickInAnotherWindow
    }

    struct Answer: Equatable, Sendable {
        /// Whether the window that the event is for still gets it.
        let reachesItsWindow: Bool
        /// What the panel is told, or nil where it is told nothing.
        let tells: Told?
    }

    private static let escape: UInt16 = 53

    /// Escape is taken only for the panel's own tree. Taking it for the whole application swallows the key in Settings, in
    /// Settings' sheets, and in every text field of every other window this app will ever have, for as long as the panel happens
    /// to be open. Any other key in another window counts as a click there.
    ///
    /// The panel's window is much larger than the glass, and none of the rest of it is the panel's to answer for: the window
    /// server hands a window only the clicks that land on a pixel it drew, and the glass's shadow is the compositor's rather than
    /// the window's. Measured on the open panel — one point outside the slab's edge, and inside its corner curve, the click goes
    /// straight through to whatever is behind. So a click beside the panel is a click elsewhere: where it lands in a window of
    /// QotaFolio it then comes here, and where it lands in another app it comes to the monitor's other watch.
    ///
    /// The batteries' button answers a click by itself, so the panel is told nothing of one there.
    func answer(in place: Place) -> Answer {
        switch (self, place) {
        case (.key(Self.escape), .panel): Answer(reachesItsWindow: false, tells: .escape)
        case (.key(Self.escape), _), (_, .panel), (_, .batteries): Answer(reachesItsWindow: true, tells: nil)
        case (_, .elsewhere): Answer(reachesItsWindow: true, tells: .clickInAnotherWindow)
        }
    }
}
