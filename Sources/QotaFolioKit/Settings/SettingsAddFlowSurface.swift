import Kit
import Observation
import SwiftUI

/// Settings, as the panel has to see it to know who has the sign-in, and the way to hand it one.
///
/// `Observable`, because the panel's body reads the two facts and is drawn again when one changes.
@MainActor public protocol SettingsAddFlowPresenting: AnyObject, Observable {
    var windowIsOnScreen: Bool { get }
    var uninstallIsIdle: Bool { get }

    /// Brings Settings' window in front of the person, for a sign-in that began in the panel or that the browser hands back.
    /// The panel takes itself off the screen before it calls this.
    func bringAddFlowSurfaceForward()
}

extension SignInPlace {
    /// Who has the flow's sign-in now, beside a Settings, or with none when no window was ever wired.
    @MainActor static func having(_ flow: any AddFlowPresenting, beside settings: (any SettingsAddFlowPresenting)?) -> SignInPlace? {
        having(flow.activeFlow, settingsAreOpen: settings?.windowIsOnScreen ?? false, uninstallIsIdle: settings?.uninstallIsIdle ?? true)
    }
}

/// The add-account flow as the Settings window presents it.
///
/// The same projection the panel renders, sized for a sheet. Every step but the
/// one that saves carries its own dismissal — Cancel on the live steps, Dismiss on a
/// terminal failure — and each of those is the `.cancelAction`, so Escape closes
/// the sheet through the flow rather than behind its back.
public struct SettingsAddFlowSheet: View {
    private let addFlow: any AddFlowPresenting

    public init(addFlow: any AddFlowPresenting) {
        self.addFlow = addFlow
    }

    public var body: some View {
        AddFlowView(addFlow: addFlow)
            .frame(width: 460)
            // A sheet exists for exactly as long as it is presented, so this rendering being
            // evaluated at all means the user is looking at it. Said out loud rather than left to
            // the environment default: this is one of the flow's two surfaces, and the other one
            // answers here too. A reader who greps for the value finds both suppliers.
            .environment(\.surfaceIsOnScreen, true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Add account")
            .accessibilityIdentifier(SettingsAXIdentifiers.addFlow)
            .onAppear { AccessibilityAnnouncer.screenChanged() }
    }
}
