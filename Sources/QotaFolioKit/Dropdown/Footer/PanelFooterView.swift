import SwiftUI
import Kit
import Graph

/// The panel's own chrome, and one fact about the panel itself: when its readings were last
/// updated, then the button that switches the cards between regular and compact, then `+`, then the
/// `…` menu that holds Refresh Now, Compact Cards, Settings… and Quit — the way Apple's own menu-bar
/// panels keep one entry at the bottom. The button is the menu's Compact Cards in view, and both are there
/// only when there is an account, as `+` is. `FooterWords` says what is offered and in which words. No sentence
/// about the accounts lives here; the cards say everything there is to say about them.
public struct PanelFooterView: View {
    private let store: any AccountsStoring
    private let presses: AccountPresses
    private let hasAccount: Bool

    @Environment(\.openQotaFolioSettings) private var openSettings
    @Environment(\.quitQotaFolio) private var quit
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.appClock) private var appClock

    public init(
        store: any AccountsStoring,
        presses: AccountPresses,
        hasAccount: Bool
    ) {
        self.store = store
        self.presses = presses
        self.hasAccount = hasAccount
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            if let updated = FooterWords.updated(store.readings, in: TimeWords(locale: locale, timeZone: timeZone, now: appClock.now())) {
                Text(verbatim: updated.drawn)
                    .font(Tokens.Typography.captionFigures.font)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .accessibilityLabel(Text(verbatim: updated.aloud))
            }

            Spacer(minLength: 4)

            if words.offersCompactCards {
                CompactCardsToggle()
                    .toggleStyle(CompactCardsButtonStyle())
                    .padding(.vertical, -6)
                    .accessibilityIdentifier(AXIdentifiers.footerCompactCardsButton)
            }

            if words.offersAdd {
                let adding = presses.adding
                PanelChromeButton(symbol: "plus", label: AccountActionWords.add, help: FooterWords.add(fullListReason: adding.fullListReason)) {
                    presses.add()
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(!adding.mayBegin)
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

    private var moreMenu: some View {
        Menu {
            Button(FooterWords.refresh(isRunning: store.isRefreshing)) {
                store.requestRefreshAll()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(!store.canRefresh(hasAccount: hasAccount))
            .accessibilityIdentifier(AXIdentifiers.footerRefresh)

            if words.offersCompactCards {
                CompactCardsToggle()
                    .accessibilityIdentifier(AXIdentifiers.footerCompactCards)
            }

            Divider()

            Button("Settings…") {
                openSettings()
            }
            .keyboardShortcut(",", modifiers: .command)
            .accessibilityIdentifier(AXIdentifiers.footerSettings)

            Divider()

            Button("Quit QotaFolio") {
                quit()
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
        .help(words.menu)
        .accessibilityLabel(words.menuAloud)
        .accessibilityIdentifier(AXIdentifiers.footerMore)
    }

    private var words: FooterWords { FooterWords(hasAccount: hasAccount) }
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

/// The panel's control style: the first ink, which the menus beside it draw their glyphs in, a circular wash on
/// hover, 0.96 on press, dimmed when disabled. Hit target 40 pt whatever the glyph.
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
            .foregroundStyle(isEnabled ? AnyShapeStyle(.primary) : AnyShapeStyle(.quaternary))
            .background(
                Color.primary.opacity(hovered && isEnabled ? PanelChrome.hoverWash(contrast) : 0),
                in: Circle()
            )
            .frame(width: PanelMetrics.hitTarget, height: PanelMetrics.hitTarget)
            .contentShape(Rectangle())
            .scaleEffect(PanelMotion.pressedScale(isPressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(PanelMotion.hover, value: hovered)
            .animation(PanelMotion.press, value: configuration.isPressed)
            .onHover { hovered = $0 }
    }
}
