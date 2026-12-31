import SwiftUI
import Kit
import Graph

/// The items of an account's menu, in their groups with a line between them, as `AccountItems` lists them. A card's `…`, a
/// right-click anywhere on the card, Control-Return on the card that has the keyboard and a row's `…` in Settings draw it.
struct AccountMenuItems: View {
    let groups: [[AccountItem]]
    /// The accessibility identifier of an item, or nil for one that has none.
    var identifier: (AccountItem.Action) -> String? = { _ in nil }
    let press: @MainActor (AccountItem.Action) -> Void

    var body: some View {
        ForEach(Array(groups.enumerated()), id: \.offset) { place, group in
            if place > 0 { Divider() }
            ForEach(group) { item in
                Button(role: item.isDestructive ? .destructive : nil) {
                    press(item.action)
                } label: {
                    if let symbol = item.symbol { Label(item.title, systemImage: symbol) } else { Text(item.title) }
                }
                .disabled(!item.mayBePressed)
                .accessibilityIdentifier(identifier(item.action) ?? "", isEnabled: identifier(item.action) != nil)
            }
        }
    }
}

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
