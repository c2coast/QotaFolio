import SwiftUI
import QotaFolioCore

public struct BrowserStep: View {
    public let authorizationURL: URL
    public let reopen: () -> Void
    public let cancel: () -> Void

    public init(
        authorizationURL: URL,
        reopen: @escaping () -> Void,
        cancel: @escaping () -> Void
    ) {
        self.authorizationURL = authorizationURL
        self.reopen = reopen
        self.cancel = cancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label {
                Text(verbatim: "Waiting for \(authorizationURL.host() ?? authorizationURL.absoluteString) to confirm…")
                    .font(.title3.weight(.semibold))
            } icon: {
                Image(systemName: "safari")
                    .foregroundStyle(Color.accentColor)
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(AXIdentifiers.browserStatus)

            Text("Finish signing in in your browser. You can reopen the same authorization page without restarting this sign-in.")
                .font(.body)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier(AXIdentifiers.authCancel)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)

                Spacer()

                Button(action: reopen) {
                    Label("Open browser again", systemImage: "arrow.up.forward.app")
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier(AXIdentifiers.browserOpenAgain)
            }
        }
    }
}
