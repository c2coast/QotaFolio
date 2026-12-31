import Observation
import SwiftUI

/// Settings, as the panel has to see it to know who has the sign-in, and the way to hand it one.
///
/// `Observable`, because the panel's body reads the two facts and is drawn again when one changes.
@MainActor public protocol SettingsAddFlowPresenting: AnyObject, Observable {
    var windowIsOnScreen: Bool { get }
    var uninstallIsIdle: Bool { get }
    /// The failed step that he has heard on the sheet. The panel asks it when he opens the panel.
    var heardStep: HeardStep { get }

    /// Brings Settings' window in front of the person, for a sign-in that begins while Settings has it or that the browser
    /// hands back, and for a failed one that he has not heard when he opens the panel. The panel takes itself off the screen before it calls this.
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

    /// Where the sign-in's view says which failed step he has heard. The panel and Settings each hand their own to their views.
    @Entry var heardStep: HeardStep?
}

/// The failed step that the person has heard in one place (`SpokenArrival.heard`). The sign-in's view writes it. The panel's
/// controller owns the panel's, and Settings' presenter owns the sheet's. The controller reads both: its own when the
/// batteries put the panel away, and the sheet's when he opens the panel.
@MainActor public final class HeardStep {
    var step: AccountFlowPhase?
}
