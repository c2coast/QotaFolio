/// Whether a new version waits to install because the person uses QotaFolio outside its windows: an install quits the app.
/// While QotaFolio is the active app it waits as well, and that is `InstallGate`'s to know.
public nonisolated enum UpdateHold {
    /// It waits while the panel is open, and while a sign-in is under way: one that waits for him in the browser or on a
    /// code, or is finishing. A sign-in that failed holds nothing: it can stay on screen for good, and while an install
    /// waits Sparkle looks for no newer version.
    ///
    /// Naming an account holds nothing by itself. In the panel the open panel holds the install. On Settings nothing does
    /// once he turns to another app, so an update can close Settings under a name he is typing. This is a fault. A test
    /// holds it.
    public static func holds(panelIsOpen: Bool, step: AccountFlowPhase?) -> Bool {
        switch step {
        case _ where panelIsOpen: true
        case .starting, .waitingInBrowser, .awaitingDeviceCode, .exchanging, .storing: true
        case .naming, .failed, nil: false
        }
    }
}
