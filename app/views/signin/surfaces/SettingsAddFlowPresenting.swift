import Observation
import SwiftUI

/// Settings, as the panel has to see it to know who has the sign-in, and the way to hand it one.
///
/// `Observable`, because the panel's body reads the two facts and is drawn again when one changes.
@MainActor public protocol SettingsAddFlowPresenting: AnyObject, Observable {
    var windowIsOnScreen: Bool { get }
    var uninstallIsIdle: Bool { get }

    /// Brings Settings' window in front of the person, for a sign-in that begins while Settings has it or that the browser
    /// hands back. The panel takes itself off the screen before it calls this.
    func bringAddFlowSurfaceForward()
}

extension SignInPlace {
    /// Who has the flow's sign-in now, given Settings, or nil for Settings when no window was wired.
    @MainActor static func having(_ flow: any AddFlowPresenting, beside settings: (any SettingsAddFlowPresenting)?) -> SignInPlace? {
        having(flow.activeFlow, settingsAreOpen: settings?.windowIsOnScreen ?? false, uninstallIsIdle: settings?.uninstallIsIdle ?? true)
    }
}

extension EnvironmentValues {
    /// Who has the sign-in, which `PanelRoot` says and the panel's body draws by. Drawn without `PanelRoot`, the panel's
    /// body shows no sign-in.
    @Entry var signInPlace: SignInPlace?

    /// Where the panel's sign-in says which step he has heard. None on Settings, which nobody asks.
    @Entry var heardStep: HeardStep?
}

/// The step of a sign-in that the person has heard in the panel (`SpokenArrival.heard`). The sign-in's view writes it, and
/// the panel's controller, which owns it, reads it when the batteries are pressed.
@MainActor public final class HeardStep {
    var step: AccountFlowPhase?
}
