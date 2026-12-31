import SwiftUI

/// The scrolling of the panel's list, which a card asks to show it when it opens.
///
/// A `ScrollPosition` told to scroll in an animation goes on a curve and at a moment of AppKit's own: the card opens
/// first and the list follows an eighth of a second behind. So the list is told where to be on every frame, by the
/// spring that opens the card, and the two are one motion.
@MainActor @Observable final class CardScroll {
    fileprivate var position = ScrollPosition()
    fileprivate var travel = ListTravel()
    @ObservationIgnored fileprivate var list = ListScroll()
    /// How far under the slab's top the list begins: the height of the row about hidden batteries, or nothing.
    @ObservationIgnored fileprivate var top = 0.0
    /// Where the travel's curve is.
    @ObservationIgnored fileprivate var now = 0.0
    /// The mark among the cards. The list's own scroll view is the one that encloses it.
    @ObservationIgnored weak var mark: NSView?

    /// Scrolls the list until the card shows, by its top and its bottom in the space `panelList`.
    ///
    /// The distance is worked out on the main actor's next turn, a frame at most: the card says where it will rest
    /// while the list is still being laid out, and the list's own numbers follow it. `slab` is how high the slab may be, and
    /// `PanelLayout.listHeight` says how much of it the list has.
    func show(_ card: ClosedRange<Double>, margin: Double, slab: Double, animation: Animation?) {
        Task { go(to: list.offset(showing: card, margin: margin, maxHeight: PanelLayout.listHeight(slab: slab, above: top)), animation: animation) }
    }

    /// Sends a travel that is under way back to where it began, because the card it went to show has closed. With none
    /// under way the list stays, and a list that is now too short comes back by itself as its cards shrink.
    func turnBack(slab: Double, animation: Animation?) {
        Task {
            guard travel.isUnderWay(at: now) else { return }
            go(to: list.offset(nearest: travel.start, maxHeight: PanelLayout.listHeight(slab: slab, above: top)), animation: animation)
        }
    }

    private func go(to end: Double, animation: Animation?) {
        guard end != list.offset || travel.isUnderWay(at: now) else { return }
        withAnimation(animation) { travel = travel.next(from: list.offset, to: end, now: now) }
    }

    /// The person has scrolled the list to `offset`, and it is his: a travel that is under way is given up. The list is
    /// told to be where he put it, because the travel's last frame may still wait to be laid out, and would undo his.
    fileprivate func giveUp(at offset: Double) {
        guard travel.isUnderWay(at: now) else { return }
        travel = travel.givenUp()
        position.scrollTo(y: offset)
    }
}

/// The list itself, a view of its own so that a frame of its scrolling lays out no card again.
struct ScrollingCards<Content: View>: View {
    @Bindable var scroll: CardScroll
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView(.vertical) { content.coordinateSpace(.panelList).background { ListMark(scroll: scroll).frame(width: 0, height: 0) } }
            .scrollPosition($scroll.position)
            .onScrollGeometryChange(for: ListScroll.self) { geometry in
                ListScroll(offset: geometry.contentOffset.y, contentHeight: geometry.contentSize.height, footerHeight: geometry.contentInsets.bottom)
            } action: { [scroll] _, list in
                scroll.list = list
            }
            .onGeometryChange(for: Double.self) { $0.frame(in: .panelSlab).minY } action: { [scroll] in scroll.top = $0 }
            // AppKit says this of every scroll of a person's and of none of the app's. SwiftUI's scroll phase is less: it
            // stays idle while a plain mouse wheel turns, because AppKit brackets no gesture around a wheel. AppKit says it
            // of every scroll view in the app, Settings' too, so the list acts on its own scroll view's word alone.
            .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didLiveScrollNotification)) { [scroll] said in
                guard let list = said.object as? NSScrollView, list === scroll.mark?.enclosingScrollView else { return }
                scroll.giveUp(at: list.contentView.bounds.minY)
            }
            .modifier(Travelling(scroll: scroll, travel: scroll.travel))
    }
}

/// An empty view behind the cards, by which the list knows its own scroll view, since SwiftUI hands out none. It takes no
/// room and moves no card. Without it no scroll would give up a travel.
private struct ListMark: NSViewRepresentable {
    let scroll: CardScroll

    func makeNSView(context: Context) -> NSView {
        let mark = NSView()
        scroll.mark = mark
        return mark
    }

    func updateNSView(_ mark: NSView, context: Context) {}
}

/// Puts the list where its travel is on each frame of the curve.
private struct Travelling: ViewModifier, Animatable {
    let scroll: CardScroll
    let travel: ListTravel
    var animatableData: Double

    init(scroll: CardScroll, travel: ListTravel) {
        (self.scroll, self.travel, animatableData) = (scroll, travel, travel.reach)
    }

    func body(content: Content) -> some View {
        content.onChange(of: animatableData) { _, now in
            scroll.now = now
            guard !travel.isGivenUp else { return }
            scroll.position.scrollTo(y: travel.offset(at: now))
        }
    }
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    /// What the panel's list scrolls: the cards, and what stands above and below them.
    static var panelList: NamedCoordinateSpace { .named("panel.list") }
    /// The slab, from its top.
    static var panelSlab: NamedCoordinateSpace { .named("panel.slab") }
}
