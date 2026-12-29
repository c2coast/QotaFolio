import SwiftUI

/// The scrolling of the panel's list, which a card asks to show it when it opens.
///
/// A `ScrollPosition` told to scroll in an animation goes on a curve and at a moment of AppKit's own: the card opened
/// first and the list followed an eighth of a second behind. So the list is told where to be on every frame, by the
/// spring that opens the card, and the two are one motion.
@MainActor @Observable final class CardScroll {
    fileprivate var position = ScrollPosition()
    fileprivate var travel = ListTravel()
    @ObservationIgnored fileprivate var list = ListScroll()
    /// Where the travel's spring is.
    @ObservationIgnored fileprivate var leg = 0.0

    /// Scrolls the list until the card shows, by its top and its bottom in the space `panelList`.
    ///
    /// The distance is worked out on the main actor's next turn, a frame at most: the card says where it will rest
    /// while the list is still being laid out, and the list's own numbers follow it.
    func show(_ card: ClosedRange<Double>, margin: Double, maxHeight: Double, animation: Animation?) {
        Task {
            let offset = list.offset(showing: card, margin: margin, maxHeight: maxHeight)
            guard offset != list.offset else { return }
            withAnimation(animation) { travel = travel.next(from: list.offset, to: offset, now: leg) }
        }
    }
}

/// The list itself, a view of its own so that a frame of its scrolling lays out no card again.
struct ScrollingCards<Content: View>: View {
    @Bindable var scroll: CardScroll
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical) { content.coordinateSpace(.panelList) }
            .scrollPosition($scroll.position)
            .onScrollGeometryChange(for: ListScroll.self) { geometry in
                ListScroll(offset: geometry.contentOffset.y, contentHeight: geometry.contentSize.height, footerHeight: geometry.contentInsets.bottom)
            } action: { [scroll] _, list in
                scroll.list = list
            }
            .modifier(Travelling(scroll: scroll, travel: scroll.travel))
    }
}

/// Puts the list where its travel is on each frame of the spring.
private struct Travelling: ViewModifier, Animatable {
    let scroll: CardScroll
    let travel: ListTravel
    var animatableData: Double

    init(scroll: CardScroll, travel: ListTravel) {
        (self.scroll, self.travel, animatableData) = (scroll, travel, travel.leg)
    }

    func body(content: Content) -> some View {
        content.onChange(of: animatableData) { _, leg in
            scroll.leg = leg
            scroll.position.scrollTo(y: travel.offset(at: leg))
        }
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// What the panel's list scrolls: the cards, and what stands above and below them.
    static var panelList: NamedCoordinateSpace { .named("panel.list") }
}
