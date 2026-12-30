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
        return offset(nearest: wanted, maxHeight: maxHeight)
    }

    /// The offset nearest `wanted` that the list can have at its present content.
    func offset(nearest wanted: Double, maxHeight: Double) -> Double {
        max(0, min(wanted, contentHeight - min(contentHeight, maxHeight - footerHeight)))
    }
}

/// The travel of the list to an offset. A curve moves `reach`, in points, and `base` is where the list would be with
/// `reach` at zero.
///
/// A new travel moves `base` at once, so that the list goes on from where it is, and `reach` alone on the curve. The
/// curve's value never jumps, so a spring that is sent elsewhere halfway keeps its speed.
nonisolated struct ListTravel: Equatable, Sendable {
    private(set) var reach = 0.0
    /// Where the list was when the travel began.
    private(set) var start = 0.0
    private(set) var isGivenUp = false
    private var base = 0.0

    /// The travel after this one, for a list that is at `offset` while the curve is at `now`.
    func next(from offset: Double, to end: Double, now: Double) -> ListTravel {
        var next = ListTravel()
        (next.base, next.start, next.reach) = (offset - now, offset, end - (offset - now))
        return next
    }

    /// This travel, given up: the list no longer follows the curve. The curve runs on to its end, because SwiftUI stops no
    /// animation: a value set while one runs is moved by what is left of it.
    func givenUp() -> ListTravel {
        var next = self
        next.isGivenUp = true
        return next
    }

    /// Where the list belongs when the curve is at `now`.
    func offset(at now: Double) -> Double { base + now }

    func isUnderWay(at now: Double) -> Bool { !isGivenUp && now != reach }
}
