import Kit
import SwiftUI

@MainActor public func projectedVisibleAccounts(
    _ accounts: [Account],
    using visibility: any AccountVisibilityControlling
) -> [Account] {
    accounts.filter { visibility.isVisible($0.id) }
}

/// What the panel shows: the accounts as cards on one glass slab, or the body the catalog's
/// state calls for instead.
public struct PanelContentView: View {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let addFlow: any AddFlowPresenting
    private let visibility: any AccountVisibilityControlling
    /// Whether macOS put the batteries on the bar. Read in `body`; a refusal draws one sentence.
    private let menuBarPlacement: () -> MenuBarPlacement
    /// The Health list, whose first steps the panel shows under the cards, or under the ask for a first account.
    private let health: HealthBoard
    /// The card that is open when the panel is first drawn.
    private let opened: AccountID?

    @Environment(\.openQotaFolioSettings) private var openSettings
    /// Who has the sign-in. The panel draws it only when the panel has it.
    @Environment(\.signInPlace) private var signInPlace
    /// The panel's prompt. See `AccountPromptState` for why it is the panel's and not this view's.
    @Environment(AccountPromptState.self) private var accountPrompt
    /// The scrolling of the cards, which one of them asks to show it when it opens.
    @State private var scroll = CardScroll()
    @State private var lastManualRefreshAnnouncementID: UInt64?

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        addFlow: any AddFlowPresenting,
        visibility: any AccountVisibilityControlling,
        health: HealthBoard,
        opened: AccountID? = nil,
        menuBarPlacement: @escaping () -> MenuBarPlacement = { .placed }
    ) {
        self.catalog = catalog
        self.store = store
        self.addFlow = addFlow
        self.visibility = visibility
        self.menuBarPlacement = menuBarPlacement
        self.health = health
        self.opened = opened
    }

    public var body: some View {
        VStack(spacing: 0) {
            if menuBarPlacement().showsRowInPanel {
                MenuBarPlacementAdvisoryRow()
                    .padding([.horizontal, .top], PanelMetrics.panelPadding)
            }
            content
        }
        .accessibilityElement(children: .contain)
        // The first steps read the Health list while the panel shows and they are not over.
        .task(id: store.isPanelVisible && !health.firstStepsAreOver) {
            guard store.isPanelVisible, !health.firstStepsAreOver else { return }
            await health.watch()
        }
        .onAppear {
            consumeConnectedAnnouncementIfNeeded()
            announceManualRefreshIfNeeded()
        }
        .onChange(of: store.isPanelVisible) { wasVisible, isVisible in
            guard !wasVisible, isVisible else { return }
            consumeConnectedAnnouncementIfNeeded()
        }
        .onChange(of: addFlow.pendingConnectedAnnouncement) { _, announcement in
            guard announcement != nil, store.isPanelVisible else { return }
            consumeConnectedAnnouncementIfNeeded()
        }
        .onChange(of: store.manualRefresh) { _, _ in
            announceManualRefreshIfNeeded()
        }
        .onChange(of: addFlow.activeFlow) { previous, current in
            guard store.isPanelVisible,
                  previous != nil,
                  current == nil
            else { return }
            AccessibilityAnnouncer.layoutChanged()
        }
    }

    @ViewBuilder private var content: some View {
        switch panelBody(
            loadState: catalog.loadState,
            signInPlace: signInPlace,
            hasAccountPrompt: promptedAccount(accountPrompt.prompt, in: presentedAccounts) != nil,
            accountCount: catalog.accounts.count,
            visibleAccountCount: presentedAccounts.count
        ) {
        case .catalogUnavailable:
            CatalogUnreadableView(advisory: catalog.recoveryAdvisory)
        case .addFlow:
            // At its own height, so that a slab too low for a step keeps the step's end, where its buttons are.
            AddFlowView(addFlow: addFlow)
                .fixedSize(horizontal: false, vertical: true)
        case .loading:
            loadingState
        case .noAccounts:
            EmptyStateView(
                catalog: catalog,
                store: store,
                presses: presses,
                health: health
            )
        case .accountPrompt:
            accountPromptContent
        case .noVisibleAccounts:
            noVisibleAccountsContent
        case .accounts:
            accountListContent
        }
    }

    /// The cards, scrolling when the fleet outgrows the panel, with the footer pinned beneath
    /// them on a hard scroll edge.
    private var accountListContent: some View {
        ScrollingCards(scroll: scroll) {
            VStack(spacing: 0) {
                if let advisory = catalog.recoveryAdvisory {
                    CatalogRecoveryAdvisoryRow(
                        advisory: advisory,
                        loadState: catalog.loadState
                    )
                    .padding(.bottom, PanelMetrics.cardGap)
                }

                AccountListView(
                    catalog: catalog,
                    store: store,
                    visibility: visibility,
                    presses: presses,
                    scroll: scroll,
                    opened: opened
                )

                FirstStepsView(board: health, above: PanelMetrics.cardGap)
            }
            .padding(PanelMetrics.panelPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0) {
            PanelFooterView(
                store: store,
                presses: presses,
                hasAccount: true
            )
        }
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        // The list's own ceiling. The row about hidden batteries stands above the list and adds its height, where the screen has it.
        .frame(maxHeight: PanelLayout.preferredMaxHeight)
    }

    /// The panel while it waits for an answer about one account.
    ///
    /// Everything else goes: no scrolling list behind the question, and no footer, so there is no
    /// way to start a second change while this one is unanswered. The list draws the prompt, and
    /// its buttons press `AccountPresses`.
    private var accountPromptContent: some View {
        AccountListView(
            catalog: catalog,
            store: store,
            visibility: visibility,
            presses: presses
        )
        .padding(20)
    }

    private var noVisibleAccountsContent: some View {
        VStack(spacing: 0) {
            VStack(spacing: 16) {
                VStack(spacing: 8) {
                    Text("No visible accounts")
                        .font(.title3.weight(.semibold))

                    Text("Your accounts remain connected. Open Settings to show an account in the panel and status strip.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                Button {
                    openSettings()
                } label: {
                    Label("Open Settings…", systemImage: "gearshape")
                        .frame(minWidth: 160, minHeight: PanelMetrics.hitTarget)
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(24)

            PanelFooterView(
                store: store,
                presses: presses,
                hasAccount: true
            )
        }
    }

    private var loadingState: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.small)
            Text("Loading accounts…")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .accessibilityElement(children: .combine)
    }

    private var presses: AccountPresses {
        AccountPresses(list: catalog, signIns: addFlow, visibility: visibility)
    }

    private var presentedAccounts: [Account] {
        projectedVisibleAccounts(catalog.accounts, using: visibility)
    }

    private func consumeConnectedAnnouncementIfNeeded() {
        guard store.isPanelVisible,
              let accountID = addFlow.consumeConnectedAnnouncement()
        else { return }
        let name = catalog.accounts.first { $0.id == accountID }?.name
        guard let sentence = ConnectedWord.sentence(of: name, isHidden: !visibility.isVisible(accountID), in: .panel) else { return }
        AccessibilityAnnouncer.layoutChanged()
        AccessibilityAnnouncer.announce(sentence)
    }

    private func announceManualRefreshIfNeeded() {
        guard store.isPanelVisible,
              case .some(.completed(let id, let read)) = store.manualRefresh,
              lastManualRefreshAnnouncementID != id
        else { return }
        lastManualRefreshAnnouncementID = id

        AccessibilityAnnouncer.announce(RefreshSentence.after(shown: presentedAccounts.map(\.id), read: read))
    }
}
