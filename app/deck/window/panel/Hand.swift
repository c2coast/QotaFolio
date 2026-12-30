// The owner's hand on a Deck: a press, a drag and a resize through the grip, a let-go that keeps the place or settles
// home, a double-click that sends the Deck home, and the hide button's press, which goes to the holder. A place is kept against what the Deck lies on, its pane or its
// window, under that kind in the memory, and home is that one's home.
import AppKit
import DeckWindow
import Foundation

extension WindowDeck: GripHolder {
    /// How long the Deck takes to settle home when let go near it, and when sent home by a double-click, on a curve
    /// that starts fast and lands softly with no bounce: no force was applied, so nothing overshoots.
    static let settle = (letGo: 0.18, home: 0.2)
    static let curve = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)

    func grab(_ zone: Zone, clicks: Int) {
        stopSettle()
        if clicks >= 2 {
            if let anchor { remember(nil, against: anchor.reference) }
            settleHome(over: Self.settle.home)
            return
        }
        follower.ownerDrag(true)
        gesture = Gesture(zone: zone, mouse: mac.mouse(), start: panel.frame)
        loops?.update()
    }

    func drag() {
        guard let gesture else { return }
        panel.setFrame(gesture.frame(mouse: mac.mouse(), smallest: smallest), display: true)
    }

    func letGo() {
        guard let held = gesture else { return }
        gesture = nil
        guard let anchor, let screen else {
            follower.ownerDrag(false)
            return
        }
        let current = memory[anchor.reference] ?? anchor.homePlace(screen: screen)
        let place = held.place(
            letGoAt: panel.frame, in: Surroundings(window: anchor.rect, screen: screen, smallest: smallest),
            home: anchor.home(screen: screen, smallest: smallest), current: current)
        remember(place, against: anchor.reference)
        if place == nil { settleHome(over: Self.settle.letGo) } else { follower.ownerDrag(false) }
        loops?.update()
    }

    func pressHide() {
        hidePressed?()
    }

    func canShrink(from zone: Zone) -> Bool {
        let size = panel.frame.size
        return smallest.allows(CGSize(width: size.width - (zone.xSide == 0 ? 0 : 1), height: size.height - (zone.ySide == 0 ? 0 : 1)))
    }

    /// Keeps the place against a kind of reference, or forgets it when the Deck is at home, in the holder's preferences.
    private func remember(_ place: Place?, against reference: DeckMemory.Reference) {
        var memory = self.memory
        memory[reference] = place
        preferences.set(memory.stored, forKey: DeckMemory.key)
    }

    /// Moves the Deck to its home frame, at once under less motion. The follower stands still until it lands.
    private func settleHome(over duration: Double) {
        guard let anchor, let screen else { return }
        let home = whole(anchor.home(screen: screen, smallest: smallest))
        if look.lessMotion {
            panel.setFrame(home, display: true)
            follower.ownerDrag(false)
            loops?.update()
            return
        }
        settles += 1
        let settle = settles
        settling = true
        follower.ownerDrag(true)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = Self.curve
            panel.animator().setFrame(home, display: true)
        } completionHandler: { [weak self] in
            Task { @MainActor in self?.settled(settle) }
        }
    }

    private func settled(_ settle: Int) {
        guard settle == settles, settling else { return }
        settling = false
        follower.ownerDrag(false)
        loops?.update()
    }

    /// A press while the Deck settles takes it where it is on the screen: the settle ends at once.
    private func stopSettle() {
        guard settling else { return }
        settles += 1
        settling = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            panel.animator().setFrame(panel.frame, display: false)
        }
    }
}
