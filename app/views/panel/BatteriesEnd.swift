import Kit
import SwiftUI

/// The line in the gap between the fifth card and the sixth: the accounts above it are the ones with a battery in the menu
/// bar. It crosses the whole slab, as the footer's line does, because between two cards three points apart a line of their
/// own width reads as a flaw in a card's edge.
///
/// It is drawn behind the sixth card, over its top edge, inside the gap that the list leaves there, so it takes no height
/// and no card moves for it. The gap is the reach of its tooltip, and to VoiceOver it is a text of its own.
struct BatteriesEnd: View {
    /// The space between the two cards.
    let gap: Double
    /// How many accounts have a battery.
    let count: Int

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let dark = scheme == .dark, words = "The \(count) accounts above have a battery in the menu bar."
        Rectangle()
            .fill(Tokens.Surface.batteriesEnd(dark: dark, increased: contrast == .increased).color(dark: dark))
            .frame(height: 1)
            .frame(height: gap)
            .padding(.horizontal, -Tokens.Panel.padding)
            .contentShape(Rectangle())
            .help(words)
            .accessibilityElement()
            .accessibilityLabel(words)
            .accessibilityAddTraits(.isStaticText)
            .offset(y: -gap)
    }
}
