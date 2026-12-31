import SwiftUI

/// The sign-in as Settings shows it: the view that the panel draws, sized for a sheet.
///
/// Every step but the one that saves carries its own way out, Cancel or Dismiss, whose key is Escape. So Escape closes the
/// sheet through the sign-in, and not behind its back.
public struct SettingsAddFlowSheet: View {
    private let addFlow: any AddFlowPresenting

    public init(addFlow: any AddFlowPresenting) {
        self.addFlow = addFlow
    }

    public var body: some View {
        AddFlowView(addFlow: addFlow)
            .frame(width: 460)
            // A sheet that is drawn is on screen. It is said here so that each of the sign-in's two surfaces answers for
            // itself.
            .environment(\.surfaceIsOnScreen, true)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Add account")
            .accessibilityIdentifier(SettingsAXIdentifiers.addFlow)
            .onAppear { AccessibilityAnnouncer.screenChanged() }
    }
}
