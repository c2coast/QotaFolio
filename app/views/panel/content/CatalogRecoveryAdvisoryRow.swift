import SwiftUI

/// The grey note about sign-ins in the Keychain, in the words of `CatalogAdvisoryPresentation`. The panel puts it in the ask
/// for a first account and on the screen of a list that cannot be read, when the catalog has an advisory. Beside a list that
/// is read, or not read yet, it has no words and draws nothing.
struct CatalogRecoveryAdvisoryRow: View {
    let advisory: CatalogRecoveryAdvisory
    let loadState: CatalogLoadState

    init(advisory: CatalogRecoveryAdvisory, loadState: CatalogLoadState) {
        self.advisory = advisory
        self.loadState = loadState
    }

    var body: some View {
        if let presentation = CatalogAdvisoryPresentation.make(
            advisory: advisory,
            loadState: loadState
        ) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: "info.circle")
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)

                Text(presentation.message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(presentation.message)
            .accessibilityIdentifier(AXIdentifiers.catalogRecoveryAdvisory)
        }
    }
}
