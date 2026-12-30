/// Where a sign-in shows: in the panel under the batteries, or in the sheet on Settings. There is one sign-in at a time, and
/// one of the two has it.
///
/// The files of this folder are the rules of that place, as values. Each takes what a controller or a view knows at a
/// moment and gives back what to do. `MenuBarPanelController`, `SettingsWindowPresenter` and the views ask them, and carry
/// the answer out through the functions of `app/views/signin/mac/`.
nonisolated enum SignInPlace: Equatable, Sendable {
    case panel
    case settings

    /// Who has the sign-in, or nil when there is none.
    ///
    /// Settings has it while its window is open: a person opens the panel to read a number, and that does not take a
    /// sign-in out of a sheet. While Uninstall has something on Settings, the panel has it, so a sign-in never lies over the
    /// question of a removal.
    static func having(_ step: AccountFlowPhase?, settingsAreOpen: Bool, uninstallIsIdle: Bool) -> SignInPlace? {
        guard step != nil else { return nil }
        return settingsAreOpen && sheetIsAskedFor(step, uninstallIsIdle: uninstallIsIdle) ? .settings : .panel
    }

    /// Whether Settings asks for the sign-in's sheet.
    ///
    /// It is not the question above: Settings' content does not ask whether its window is open. It asks for the sheet before
    /// the window is known to be open, and a Settings that was opened once and closed asks for it too, while the panel has
    /// the sign-in. That second one is a fault, kept until it is addressed on its own.
    static func sheetIsAskedFor(_ step: AccountFlowPhase?, uninstallIsIdle: Bool) -> Bool {
        step != nil && uninstallIsIdle
    }
}
