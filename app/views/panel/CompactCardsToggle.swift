import Kit
import SwiftUI

/// The switch between regular and compact cards. The panel's footer shows it twice: as an item of the `…` menu, with a
/// checkmark while the cards are compact, and in view beside `+`, in `CompactCardsButtonStyle`. Both are this one
/// toggle on the one choice, so they always agree. Every card changes in one motion, asked for at the change as a
/// card's opening is, so the slab travels with them.
struct CompactCardsToggle: View {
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
    }
}

/// The switch as one of the footer's buttons, in the same well, wash and hit target. Its glyph draws the cards that a
/// press gives, a list of lines or two plates, and the tip says the same in words. VoiceOver reads the toggle's own
/// label and state, which are "Compact Cards", on or off, whatever the glyph.
///
/// The cards themselves show which way the switch stands, so the button does not light up while they are compact.
struct CompactCardsButtonStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Label {
                configuration.label
            } icon: {
                Image(systemName: configuration.isOn ? "rectangle.grid.1x2" : "list.bullet")
                    .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
            }
            .labelStyle(.iconOnly)
            .font(Tokens.Typography.glyph.font)
            .frame(width: PanelMetrics.glyphWell, height: PanelMetrics.glyphWell)
        }
        .buttonStyle(PanelChromeButtonStyle())
        .help(configuration.isOn ? "Show every limit on each card" : "Make each card one line")
    }
}
