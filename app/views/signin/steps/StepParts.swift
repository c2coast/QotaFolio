import SwiftUI

/// The heading of a step that has no symbol beside it: the form, the progress step and the code.
struct StepHeading: View {
    let words: String

    var body: some View {
        Text(words)
            .font(.title3.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(AXIdentifiers.authHeading)
    }
}

/// The way out of a step that is under way. Its key is Escape.
struct CancelButton: View {
    let cancel: () -> Void

    var body: some View {
        Button("Cancel", action: cancel)
            .keyboardShortcut(.cancelAction)
            .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
            .accessibilityIdentifier(AXIdentifiers.authCancel)
    }
}
