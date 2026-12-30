import SwiftUI
import Kit
import Graph
import QotaFolioCore

/// What a person can do to one account from its card, and which of it he can do now. The list builds it, and every
/// way to it takes it from here: the `…`, a right-click anywhere on the card, Control-Return on the card that has the
/// keyboard, and VoiceOver's actions on a card of one line.
struct AccountActions {
    let account: AccountConfig
    let canMoveUp: Bool
    let canMoveDown: Bool
    let mutationBlocked: Bool
    let flowBlocked: Bool
    let rename: @MainActor () -> Void
    /// Starts the sign-in again, and puts the answer where the card can print it. The menu closes on the press, so
    /// it cannot show the answer itself.
    let reconnect: @MainActor () -> Void
    let moveToTop: @MainActor () -> Void
    let moveUp: @MainActor () -> Void
    let moveDown: @MainActor () -> Void
    let remove: @MainActor () -> Void
}

/// The actions as a menu's items.
struct AccountActionItems: View {
    let actions: AccountActions

    var body: some View {
        Button(action: actions.rename) {
            Label("Rename…", systemImage: "pencil")
        }
        .disabled(actions.mutationBlocked)

        Button(action: actions.reconnect) {
            Label("Reconnect…", systemImage: "key.fill")
        }
        .disabled(actions.mutationBlocked || actions.flowBlocked)

        Divider()

        Button(action: actions.moveToTop) {
            Label("Move to Top", systemImage: "arrow.up.to.line")
        }
        .disabled(actions.mutationBlocked || !actions.canMoveUp)
        .accessibilityIdentifier(AXIdentifiers.accountMoveToTop(actions.account.id))

        Button(action: actions.moveUp) {
            Label("Move Up", systemImage: "arrow.up")
        }
        .disabled(actions.mutationBlocked || !actions.canMoveUp)
        .accessibilityIdentifier(AXIdentifiers.accountMoveUp(actions.account.id))

        Button(action: actions.moveDown) {
            Label("Move Down", systemImage: "arrow.down")
        }
        .disabled(actions.mutationBlocked || !actions.canMoveDown)
        .accessibilityIdentifier(AXIdentifiers.accountMoveDown(actions.account.id))

        Divider()

        Button(role: .destructive, action: actions.remove) {
            Label("Remove Account", systemImage: "trash")
        }
        .disabled(actions.mutationBlocked)
    }
}

/// The `…` beside a card's header.
struct MoreActionsMenu: View {
    let actions: AccountActions
    /// Whether the card this menu belongs to is under the pointer. The `…` is always drawn, so
    /// it is reachable by keyboard; it comes forward on hover without moving anything.
    let isRaised: Bool

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hoveredSelf = false

    var body: some View {
        Menu {
            AccountActionItems(actions: actions)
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
        .help("More actions")
        .accessibilityLabel(spokenLabel)
        .accessibilityIdentifier(AXIdentifiers.accountMoreActions(actions.account.id))
    }

    /// What VoiceOver says when it reaches this button.
    ///
    /// The account's name is in it. Five of these buttons sit in one list, each opens a menu whose
    /// last item removes an account, and the tree that tells them apart tells them apart by
    /// identifier — which VoiceOver never speaks. Measured in the shipping panel with five
    /// accounts: every one of the five announced "More actions" and nothing else, so a user
    /// arriving at one by rotor or by control navigation could not tell which account they were
    /// about to rename or remove. The tooltip keeps the short wording: a pointer is already on
    /// the row it is asking about.
    private var spokenLabel: String {
        "More actions for \(actions.account.name)"
    }
}
