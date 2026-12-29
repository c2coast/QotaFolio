import SwiftUI
import Kit
import Graph
import QotaFolioCore

/// The panel's own chrome, and one fact about the panel itself: when its readings were last
/// updated, then `+`, then the `…` menu that holds Refresh Now, Compact Cards, Settings… and Quit — the way
/// Apple's own menu-bar panels keep one entry at the bottom. No sentence about the accounts
/// lives here; the cards say everything there is to say about them.
public struct PanelFooterView: View {
    private let catalog: any AccountCataloging
    private let store: any AccountsStoring
    private let addFlow: any AddFlowPresenting
    private let hasAccount: Bool
    private let showsAddButton: Bool

    @Environment(\.openQotaFolioSettings) private var openSettings
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.appClock) private var appClock

    public init(
        catalog: any AccountCataloging,
        store: any AccountsStoring,
        addFlow: any AddFlowPresenting,
        hasAccount: Bool,
        showsAddButton: Bool = true
    ) {
        self.catalog = catalog
        self.store = store
        self.addFlow = addFlow
        self.hasAccount = hasAccount
        self.showsAddButton = showsAddButton
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let updated = lastUpdated {
                let clock = TimeWords(locale: locale, timeZone: timeZone, now: appClock.now()).day(updated)
                Text(verbatim: "Updated \(clock)")
                    .font(Tokens.Typography.captionFigures.font)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .accessibilityLabel(Text(verbatim: "Readings updated at \(clock)"))
            }

            Spacer(minLength: 4)

            if showsAddButton {
                PanelChromeButton(symbol: "plus", label: "Add Account…", help: addHelp) {
                    addFlow.beginAddFlow()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(addBlocked)
                .padding(.vertical, -6)
                .accessibilityIdentifier(AXIdentifiers.footerAddAccount)
            }

            moreMenu
        }
        .padding(.leading, PanelMetrics.panelPadding + PanelMetrics.cardPadding)
        // The glyph well sits under the cards' own `…`: the same distance from the edge.
        .padding(.trailing, PanelMetrics.panelPadding + PanelMetrics.cardPadding - (PanelMetrics.hitTarget - PanelMetrics.glyphWell) / 2)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .contentShape(Rectangle())
    }

    /// Refresh, the cards' density, Settings and Quit behind one button.
    private var moreMenu: some View {
        Menu {
            Button(refreshLabel) {
                store.requestRefreshAll()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!store.canRefresh(hasAccount: hasAccount))
            .accessibilityIdentifier(AXIdentifiers.footerRefresh)

            if hasAccount { CompactCardsItem() }

            Divider()

            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityIdentifier(AXIdentifiers.footerSettings)

            Divider()

            Button("Quit QotaFolio") {
                requestQotaFolioTermination()
            }
            .keyboardShortcut("q", modifiers: .command)
            .accessibilityIdentifier(AXIdentifiers.footerQuit)
        } label: {
            PanelChromeGlyph(symbol: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .frame(width: PanelMetrics.hitTarget, height: PanelMetrics.hitTarget)
        .contentShape(Rectangle())
        .padding(.vertical, -6)
        .help(hasAccount ? "Refresh, Compact Cards, Settings, Quit" : "Refresh, Settings, Quit")
        .accessibilityLabel(hasAccount ? "More: Refresh, Compact Cards, Settings, Quit" : "More: Refresh, Settings, Quit")
        .accessibilityIdentifier(AXIdentifiers.footerMore)
    }

    /// The newest reading across the accounts, or nil before the first.
    private var lastUpdated: Date? {
        store.readings.values.compactMap(\.last?.at).max()
    }

    /// The item describes the work, not the affordance.
    private var refreshLabel: String {
        if store.isRefreshing {
            return "Refreshing…"
        }
        return "Refresh Now"
    }

    private var addBlocked: Bool {
        renderableFlow(addFlow.activeFlow) != nil
            || accountLimitReason(catalog) != nil
            || catalog.loadState == .unreadable
    }

    private var addHelp: String {
        accountLimitReason(catalog) ?? "Add an account (⌘N)"
    }
}

/// The one switch between regular and compact cards: an item of the footer's menu with a checkmark while they are
/// compact. Every card changes in one motion, asked for at the change as a card's opening is, so the slab travels
/// with them.
private struct CompactCardsItem: View {
    @Environment(CardDensityChoice.self) private var choice
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Toggle("Compact Cards", isOn: Binding {
            choice.density == .compact
        } set: { compact in
            withAnimation(PanelMotion.card(reduceMotion: reduceMotion)) {
                choice.density = compact ? .compact : .regular
            }
        })
        .accessibilityIdentifier(AXIdentifiers.footerCompactCards)
    }
}

/// One of the panel's own actions: a 13 pt symbol in a 28 pt well inside a 40 pt hit target, a
/// wash under the pointer, a quiet press.
struct PanelChromeButton: View {
    let symbol: String
    let label: String
    let help: String
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Tokens.Typography.glyph.font)
                .frame(width: PanelMetrics.glyphWell, height: PanelMetrics.glyphWell)
        }
        .buttonStyle(PanelChromeButtonStyle())
        .help(help)
        .accessibilityLabel(label)
    }
}

/// The footer menu's face: the same well and wash as the buttons beside it.
private struct PanelChromeGlyph: View {
    let symbol: String

    @Environment(\.colorSchemeContrast) private var contrast
    @State private var hovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(Tokens.Typography.glyph.font)
            .foregroundStyle(.secondary)
            .frame(width: PanelMetrics.glyphWell, height: PanelMetrics.glyphWell)
            .background(
                Color.primary.opacity(hovered ? PanelChrome.hoverWash(contrast) : 0),
                in: Circle()
            )
            .contentShape(Rectangle())
            .animation(PanelMotion.hover, value: hovered)
            .onHover { hovered = $0 }
    }
}

/// The panel's control style: secondary ink, a circular wash on hover, 0.96 on press, dimmed
/// when disabled. Hit target 40 pt whatever the glyph.
struct PanelChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelChromeButtonBody(configuration: configuration)
    }
}

/// The style's body, a view of its own so the hover state has somewhere to live.
private struct PanelChromeButtonBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(isEnabled ? AnyShapeStyle(.secondary) : AnyShapeStyle(.quaternary))
            .background(
                Color.primary.opacity(hovered && isEnabled ? PanelChrome.hoverWash(contrast) : 0),
                in: Circle()
            )
            .frame(width: PanelMetrics.hitTarget, height: PanelMetrics.hitTarget)
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .animation(PanelMotion.hover, value: hovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .onHover { hovered = $0 }
    }
}
