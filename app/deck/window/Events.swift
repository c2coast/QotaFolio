import Kit

extension SessionEvent {
    /// What happened between two values of every session's deck, as the events the binding reads. Each value holds
    /// the newest deck of every session, so a session missing from `next` has ended, and a deck with no cards has no
    /// agents now.
    ///
    /// - A focus that differs from the last value's is an event, the room's and the lead's each. A session that is
    ///   new counts as `unknown` before, so a new session that says nothing of its focus gives none.
    /// - A session whose cards go from none to some has its first agent, and from some to none has no agents.
    /// - A session's focus comes before its first agent, so a session that arrives with both binds by its focus.
    /// - The events follow `next`'s order, and the ends come last, in `last`'s order.
    public static func between(_ last: [Deck], _ next: [Deck]) -> [SessionEvent] {
        let before = Dictionary(last.map { ($0.session, $0) }, uniquingKeysWith: { _, newer in newer })
        let still = Set(next.map(\.session))
        var events: [SessionEvent] = []
        for deck in next {
            let session = SessionID(deck.session)
            let was = before[deck.session]
            if deck.focus != was?.focus ?? .unknown { events.append(.focus(session, deck.focus)) }
            if deck.leadFocus != was?.leadFocus ?? .unknown { events.append(.leadFocus(session, deck.leadFocus)) }
            let working = !deck.cards.cards.isEmpty
            let wasWorking = was.map { !$0.cards.cards.isEmpty } ?? false
            if working, !wasWorking { events.append(.firstAgent(session)) }
            if !working, wasWorking { events.append(.noAgents(session)) }
        }
        for deck in last where !still.contains(deck.session) { events.append(.ended(SessionID(deck.session))) }
        return events
    }
}
