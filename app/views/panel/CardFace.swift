import Kit

/// The form an account's card has on the panel, one of three. The density the person chose says what a closed card
/// is, and an opened card is the same in both densities.
nonisolated enum CardFace: Hashable, Sendable {
    /// Compact and closed: one line, with the account's first limit.
    case line
    /// Regular and closed: a row for each limit.
    case rows
    /// The rows, and the account's week under them.
    case opened

    init(_ density: CardDensity, isOpened: Bool) {
        self = isOpened ? .opened : density == .compact ? .line : .rows
    }

    /// How far the content sits inside the plate at the top and the bottom.
    var verticalPadding: Double { self == .line ? Tokens.Panel.linePaddingVertical : Tokens.Panel.cardPaddingVertical }
    /// The least height of the line that holds the mark and the name.
    var headerHeight: Double { self == .line ? Tokens.Panel.lineHeight : Tokens.Panel.headerHeight }
    /// The mark's side. The column it stands in is the header's on every face, so the name starts at one place.
    var markSize: Double { self == .line ? Tokens.Panel.lineMark : Tokens.Panel.markSize }
}

extension CardDensity {
    /// The space between two cards.
    nonisolated var cardGap: Double {
        switch self {
        case .regular: Tokens.Panel.cardGap
        case .compact: Tokens.Panel.lineGap
        }
    }

    /// The keyboard's ring round a card: how thick it is, and how far outside the card its middle runs. Between two
    /// compact cards it lies in the middle of the gap and touches neither.
    nonisolated var ring: (width: Double, distance: Double) {
        switch self {
        case .regular: (3, 3)
        case .compact: (2, Tokens.Panel.lineGap / 2)
        }
    }
}
