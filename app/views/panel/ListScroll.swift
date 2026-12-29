/// The panel's list, as far as showing one of its cards needs it: how far it is scrolled, the height of all it holds,
/// and the height of the footer that lies over its end.
nonisolated struct ListScroll: Equatable, Sendable {
    var offset = 0.0
    var contentHeight = 0.0
    var footerHeight = 0.0

    /// The offset that shows a card whole, with `margin` around it, by the least scrolling, or the offset it has when
    /// the card already shows. A card taller than the list shows its top.
    ///
    /// The list is as high as its content, up to `maxHeight` with the footer, and it is still growing to that height
    /// when a card has just opened. So the room is worked out here and not measured: measured, it would be the height
    /// the list grows from, and a short list would scroll a card that it is about to show whole.
    func offset(showing card: ClosedRange<Double>, margin: Double, maxHeight: Double) -> Double {
        let room = min(contentHeight, maxHeight - footerHeight)
        let top = card.lowerBound - margin, bottom = card.upperBound + margin
        let wanted = if bottom - top > room || top < offset {
            top
        } else if bottom > offset + room {
            bottom - room
        } else {
            offset
        }
        return max(0, min(wanted, contentHeight - room))
    }
}

/// One travel of the list, from an offset to another, on whatever curve moves `leg`.
///
/// `leg` counts the travels, and a curve moves it from one whole number to the next. A travel that starts while the
/// one before it is under way finds the curve short of its number, and sets its own start so that the list goes on
/// from where it is.
nonisolated struct ListTravel: Equatable, Sendable {
    private(set) var leg = 0.0
    private var start = 0.0
    private var end = 0.0

    /// The travel after this one, for a list that is at `offset` while the curve is at `now`.
    func next(from offset: Double, to end: Double, now: Double) -> ListTravel {
        let done = now - leg
        var next = ListTravel()
        (next.leg, next.start, next.end) = (leg + 1, (offset - end * done) / (1 - done), end)
        return next
    }

    /// Where the list is when the curve is at `now`.
    func offset(at now: Double) -> Double {
        end - (end - start) * (leg - now)
    }
}
