import SwiftUI
import QotaFolioCore

/// The takeover shown instead of the account list when the catalog cannot be served.
///
/// It never renders an empty account list. "We could not read it" and "you have no accounts" are
/// different sentences and only one of them can be true here, so the rows stay hidden behind this
/// view rather than being drawn as an empty, reassuring list.
///
/// The store could not say which accounts there are: a migration from version 1.0.0 that failed or
/// did not finish, a store that did not open or did not read, or a write that failed this session.
/// The app reads the store and runs the migration again at its next launch, so the one way back it
/// offers is to quit and open it again. Remove My Data, in Settings, deletes the saved sign-ins, so
/// the copy offers it only after a reopen did not help.
public struct CatalogUnreadableView: View {
    public let advisory: CatalogRecoveryAdvisory?

    @Environment(\.openQotaFolioSettings) private var openSettings

    public init(advisory: CatalogRecoveryAdvisory?) {
        self.advisory = advisory
    }

    public var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                Label {
                    Text(qfLocalized("catalog.unreadable.title", defaultValue: "Account list unavailable", comment: "Global error title when the saved account catalog is unreadable."))
                        .font(.title3.weight(.semibold))
                } icon: {
                    Image(systemName: "exclamationmark.diamond.fill")
                        .foregroundStyle(.red)
                }
                .accessibilityAddTraits(.isHeader)

                Text(explanation)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let advisory {
                    CatalogRecoveryAdvisoryRow(advisory: advisory, loadState: .unreadable)
                }

                HStack {
                    Button {
                        openSettings()
                    } label: {
                        Label(
                            qfLocalized("action.openSettings", defaultValue: "Open Settings", comment: "Open QotaFolio Settings."),
                            systemImage: "gearshape"
                        )
                    }
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.footerSettings)

                    Spacer()

                    Button {
                        requestQotaFolioTermination()
                    } label: {
                        Label(
                            qfLocalized("footer.quit", defaultValue: "Quit QotaFolio", comment: "Button that quits QotaFolio, in the panel footer and on the screen shown when the account list cannot be read."),
                            systemImage: "power"
                        )
                    }
                    .frame(minWidth: PanelMetrics.hitTarget, minHeight: PanelMetrics.hitTarget)
                    .accessibilityIdentifier(AXIdentifiers.footerQuit)
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
        }
    }

    /// The catalog-axis sentence. The advisory row below it carries the credential-axis one, so
    /// neither repeats the other.
    var explanation: String {
        qfLocalized(
            "catalog.unreadable.body",
            defaultValue: "QotaFolio couldn't read its saved accounts. Nothing has been deleted. Quit and reopen QotaFolio to try again. If the list still can't be read, Settings has the option to remove QotaFolio and start over.",
            comment: "Guidance when the saved account list cannot be read. Reopening reads it again; removing QotaFolio deletes the saved sign-ins, so it comes last."
        )
    }
}
