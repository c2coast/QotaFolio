import QotaFolioModel
import SwiftUI
import struct Kit.Provider

public struct AuthProgressStep: View {
    public let phase: AccountFlowPhase
    public let provider: AccountProvider
    public let cancel: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        phase: AccountFlowPhase,
        provider: AccountProvider,
        cancel: (() -> Void)?
    ) {
        self.phase = phase
        self.provider = provider
        self.cancel = cancel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(verbatim: "Sign in to \(Provider(provider).name)")
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(AXIdentifiers.authHeading)

            HStack(spacing: 12) {
                if reduceMotion {
                    Image(systemName: "arrow.clockwise")
                        .foregroundStyle(Color.accentColor)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
                Text(progressText)
                    .font(.body)
            }
            .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)

            if let cancel {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.authCancel)
            }
        }
    }

    private var progressText: String {
        switch phase {
        case .starting:
            "Starting sign-in…"
        case .exchanging:
            "Finishing sign-in…"
        case .storing:
            "Saving sign-in…"
        case .naming, .waitingInBrowser, .awaitingDeviceCode, .connected, .failed:
            "Starting sign-in…"
        }
    }
}
