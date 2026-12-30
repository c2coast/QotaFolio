import Kit

/// The menu bar's strip: a battery for each of the first five accounts in the panel's order, what
/// VoiceOver reads, and the tooltip, made together from Kit's value so the picture, the voice and the
/// hover never disagree. Each account's battery and words are its `AccountNow.MenuBar`: the week by
/// default, and why the newest asking brought no reading when it did not. The accounts past the fifth
/// have no battery, and the voice and the hover end with how many of them are in the panel.
///
/// The menu bar's item hands in what the app holds at a moment, and draws and speaks the strip that
/// comes back, so a test reads what the batteries say with no menu bar.
public nonisolated struct Strip: Hashable, Sendable {
    /// The most batteries the strip draws. The menu bar gives an item no more room than is left beside
    /// the notch and the other apps' items, and macOS hides an item that does not fit without telling the
    /// app. An item of five batteries is 128 points wide, and one of twenty would be 521.
    public static let most = 5

    /// The place of the last account with a battery among `visible` accounts, counted from zero, while accounts with
    /// none follow it: where the panel marks that the batteries end. None while every account has one.
    public static func lastDrawn(of visible: Int) -> Int? {
        visible > most ? most - 1 : nil
    }

    public let batteries: [Battery]
    /// "QotaFolio.", then one sentence for each battery's account, and one for the accounts with none.
    public let spoken: String
    /// One line for each battery's account, and one for the accounts with none.
    public let tooltip: String

    /// The app's list of accounts, the hidden ones among them, as far as the strip asks.
    public nonisolated enum List: Sendable {
        case loading, unreadable
        /// Read, and it holds no account.
        case empty
        /// Read, and it holds an account.
        case filled
    }

    /// The strip of the `visible` accounts of the list, in the panel's order, or the one sentence that
    /// says why there is none to show. With `session`, an account with an open session draws that
    /// session's share instead of the week's.
    ///
    /// `now` makes the account now, which runs the forecast, so it is asked only of the accounts that
    /// get a battery.
    public init<Visible>(_ list: List, visible: [Visible], session: Bool, now: (Visible) -> AccountNow) {
        switch list {
        case .unreadable:
            self.init(saying: "QotaFolio can't read its saved accounts. Open QotaFolio for details.")
        case .loading:
            self.init(saying: "Loading remaining quota.")
        case .empty:
            self.init(saying: "No accounts configured. Open QotaFolio to add one.")
        case .filled where visible.isEmpty:
            self.init(saying: "No accounts are visible. Open Settings to show one.")
        case .filled:
            let drawn = visible.prefix(Self.most)
            self.init(drawn.map(now), more: visible.count - drawn.count, session: session)
        }
    }

    /// The strip of the accounts, with `more` in the panel that have no battery. The words say the week
    /// and the session, whichever is drawn.
    init(_ accounts: [AccountNow], more: Int = 0, session: Bool) {
        batteries = accounts.map { Battery(fill: session ? Battery.session($0) ?? Battery.week($0) : Battery.week($0)) }
        var sentences = ["QotaFolio."] + accounts.map { "\($0.account.name): \($0.menuBar.spoken)." }
        var lines = accounts.map { "\($0.account.name)\($0.menuBar.fill == nil ? " —" : "") \($0.menuBar.text)" }
        if more > 0 {
            sentences.append(more == 1 ? "1 more account is in the panel." : "\(more) more accounts are in the panel.")
            lines.append("\(more) more in the panel")
        }
        spoken = sentences.joined(separator: " ")
        tooltip = lines.joined(separator: "\n")
    }

    /// A strip with no battery to draw and one sentence to say: the item stays on the bar as one
    /// empty outline, something to click, and the voice and the hover say why.
    init(saying message: String) {
        batteries = []
        spoken = "QotaFolio. \(message)"
        tooltip = message
    }
}

/// One account's battery.
public nonisolated struct Battery: Hashable, Sendable {
    /// What the fill is drawn to. None for an account with nothing to draw: the outline alone.
    public let fill: Fill?

    public nonisolated struct Fill: Hashable, Sendable {
        /// The whole percent left, 0 to 100: the fill's length. At 0, Apple's residual hairline.
        public let left: Int
        public let level: Level
    }

    static func week(_ now: AccountNow) -> Fill? {
        now.menuBar.fill.map { Fill(left: $0.left, level: $0.level) }
    }

    /// The account-wide session's own share, while it is read and open. None for an account Kit gives
    /// the outline alone, as one that needs a sign-in: its last session is on its card.
    static func session(_ now: AccountNow) -> Fill? {
        let row = now.menuBar.fill == nil ? nil : now.reading?.rows.first { $0.limit == Limit.Kind(model: nil, period: .session) }
        guard case .read(let read)? = row?.state else { return nil }
        return Fill(left: Whole.left(read.used.value), level: read.level)
    }
}
