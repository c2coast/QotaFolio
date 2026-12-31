import SwiftUI

/// The step on which the person signs in on the provider's page in his browser, and QotaFolio waits for the page to come
/// back. Of the page's address only the host is shown, because the rest holds the sign-in's own secrets.
struct BrowserStep: View {
    let authorizationURL: URL
    let reopen: () -> Void
    let cancel: () -> Void

    var body: some View {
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
                CancelButton(cancel: cancel)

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
