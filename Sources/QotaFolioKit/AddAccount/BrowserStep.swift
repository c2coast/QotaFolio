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
                Text(qfLocalized("auth.browser.waiting",
                    defaultValue: "Waiting for \(authorizationURL.host() ?? authorizationURL.absoluteString) to confirm…",
                    comment: "A browser sign-in's wait state. Only the host is shown."
                ))
                .font(.title3.weight(.semibold))
            } icon: {
                Image(systemName: "safari")
                    .foregroundStyle(Color.accentColor)
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(AXIdentifiers.browserStatus)

            Text(qfLocalized("auth.browser.body",
                defaultValue: "Finish signing in in your browser. You can reopen the same authorization page without restarting this sign-in.",
                comment: "Instructions while a browser sign-in waits for the provider's answer."
            ))
            .font(.body)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button(
                    qfLocalized("action.cancel", defaultValue: "Cancel", comment: "Cancel an in-progress operation."),
                    action: cancel
                )
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier(AXIdentifiers.authCancel)
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)

                Spacer()

                Button(action: reopen) {
                    Label(
                        qfLocalized("auth.browser.openAgain", defaultValue: "Open browser again", comment: "Reopen the live authorization URL of a browser sign-in."),
                        systemImage: "arrow.up.forward.app"
                    )
                }
                .buttonStyle(.borderedProminent)
                .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                .accessibilityIdentifier(AXIdentifiers.browserOpenAgain)
            }
        }
    }
}
