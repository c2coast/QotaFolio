import Foundation
import Kit
import Panes

extension HealthActions {
    /// Each step's action on the app's own parts, on the app's side of the Health list, because one of them asks
    /// macOS for a permission, which the views never do. Nothing here runs without a person's press. Connecting
    /// Claude Code is the connection's own press, which `AppContainer` hands the board through `HealthBoard.attach`.
    @MainActor public static func app(
        presses: AccountPresses,
        deck: DeckSwitch,
        launchAtLogin: any LoginAtStartupControlling,
        browser: any BrowserOpening,
        updateAutomatically: @escaping @MainActor () -> Void
    ) -> HealthActions {
        HealthActions(
            addAccount: { presses.add() },
            // A sign-in that does not start says nothing here: the Health list has no place for the reason.
            signIn: { _ = presses.reconnect($0) },
            connectClaudeCode: {},
            turnDeckOn: { deck.wanted = true },
            // macOS lists the app under Accessibility only once it has asked, so the press asks first, and then opens
            // the pane, where a person who said no, or whose entry went stale, turns the switch on.
            allowPanes: {
                PaneAccess.ask()
                Task { _ = await browser.open(AccessSettings.current.address) }
            },
            updateAutomatically: updateAutomatically,
            openAtLogin: { launchAtLogin.enabledBinding().wrappedValue = true },
            openLoginItemsSettings: { launchAtLogin.openLoginItemsSettings() }
        )
    }
}
