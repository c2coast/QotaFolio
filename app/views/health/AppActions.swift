import Foundation
import Panes
import QotaFolioCore

extension HealthActions {
    /// Each step's action on the app's own parts. Nothing here runs without a person's press. Connecting Claude Code
    /// arrives with the connection, through `HealthBoard.attach`; until then its button does nothing.
    @MainActor public static func app(
        addFlow: any AddFlowPresenting,
        catalog: any AccountCataloging,
        deck: DeckSwitch,
        launchAtLogin: any LoginAtStartupControlling,
        browser: any BrowserOpening
    ) -> HealthActions {
        HealthActions(
            addAccount: { addFlow.beginAddFlow() },
            signIn: { name in
                guard let account = catalog.accounts.first(where: { $0.name == name }) else { return }
                _ = addFlow.beginReauth(account.id)
            },
            connectClaudeCode: {},
            turnDeckOn: { deck.wanted = true },
            openAccessSettings: { Task { _ = await browser.open(AccessSettings.current.address) } },
            openAtLogin: { launchAtLogin.enabledBinding().wrappedValue = true },
            openLoginItemsSettings: { launchAtLogin.openLoginItemsSettings() }
        )
    }
}
