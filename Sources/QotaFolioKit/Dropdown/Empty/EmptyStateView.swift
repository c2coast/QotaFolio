import SwiftUI

public struct EmptyStateView: View {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let presses: AccountPresses
    /// The first steps, under the ask for an account, which is the first of them.
    private let health: HealthBoard

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        presses: AccountPresses,
        health: HealthBoard
    ) {
        self.catalog = catalog
        self.store = store
        self.presses = presses
        self.health = health
    }

    public var body: some View {
        // At a first launch the first steps make the empty state higher than the room of some screens. All but the footer scrolls
        // there, and the footer stays.
        ScrollView(.vertical) {
            VStack(spacing: 0) { asks }
        }
        .scrollBounceBehavior(.basedOnSize)

        PanelFooterView(
            store: store,
            presses: presses,
            hasAccount: false,
            showsAddButton: false
        )
    }

    /// The ask for a first account, and the first steps under it.
    @ViewBuilder private var asks: some View {
        VStack(spacing: 18) {
            VStack(spacing: 10) {
                BrandAssetLoader.image(.qotaFolioGlyph)
                    .resizable()
                    .renderingMode(.template)
                    .aspectRatio(contentMode: .fit)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 28, height: 28)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                Text("No accounts yet")
                    .font(.title3.weight(.semibold))

                Text("Add your accounts to see remaining quota and reset times in one place.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)

            if let advisory = catalog.recoveryAdvisory {
                CatalogRecoveryAdvisoryRow(advisory: advisory, loadState: catalog.loadState)
            }

            Button {
                presses.add()
            } label: {
                Label("Add your first account…", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: PanelMetrics.hitTarget)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("n", modifiers: .command)
            .disabled(catalog.loadState == .unreadable)
            .accessibilityIdentifier(AXIdentifiers.footerAddAccount)
        }
        // Alone, the empty state stands tall; with first steps under it, the steps hold the room.
        .frame(maxWidth: .infinity, minHeight: health.firstSteps.contains { $0.part != .accounts } ? nil : 220)
        .padding(24)

        FirstStepsView(board: health, elsewhere: [.accounts])
            .padding([.horizontal, .bottom], PanelMetrics.panelPadding)
    }
}
