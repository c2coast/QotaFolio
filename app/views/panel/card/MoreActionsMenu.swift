import SwiftUI
import Kit
import Graph

/// The menu of an account's card in the panel.
struct CardMenuItems: View {
    let account: AccountID
    let items: AccountItems
    let press: @MainActor (AccountItem.Action) -> Void

    var body: some View {
        AccountMenuItems(groups: items.panelMenu, identifier: identifier, press: press)
    }

    private func identifier(_ action: AccountItem.Action) -> String? {
        switch action {
        case .moveToTop: AXIdentifiers.accountMoveToTop(account)
        case .moveUp: AXIdentifiers.accountMoveUp(account)
        case .moveDown: AXIdentifiers.accountMoveDown(account)
        case .rename, .reconnect, .remove: nil
        }
    }
}

/// The `…` beside a card's header.
struct MoreActionsMenu: View {
    let account: Account
    let items: AccountItems
    let press: @MainActor (AccountItem.Action) -> Void
    /// Whether the card this menu belongs to is under the pointer. The `…` is always drawn, so
    /// it is reachable by keyboard; it comes forward on hover without moving anything.
    let isRaised: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hoveredSelf = false

    var body: some View {
        Menu {
            CardMenuItems(account: account.id, items: items, press: press)
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Tokens.Typography.glyph.font)
                .foregroundStyle(isRaised || hoveredSelf ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tertiary))
                .frame(width: PanelMetrics.glyphWell, height: PanelMetrics.glyphWell)
                .background(
                    Color.primary.opacity(hoveredSelf ? PanelChrome.hoverWash(contrast) : 0),
                    in: Circle()
                )
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: PanelMetrics.hitTarget, height: PanelMetrics.hitTarget)
        .contentShape(Rectangle())
        .onHover { hoveredSelf = $0 }
        .animation(PanelMotion.hover, value: isRaised)
        .animation(PanelMotion.hover, value: hoveredSelf)
        .help(AccountActionWords.Panel.moreActions)
        .accessibilityLabel(AccountActionWords.moreActions(for: account.name))
        .accessibilityIdentifier(AXIdentifiers.accountMoreActions(account.id))
    }
}
