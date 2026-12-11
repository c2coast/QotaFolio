// The loops that drive a Deck on the Mac: a slow timer, the panel's display link, a watch on left mouse-downs
// anywhere, and the system's notices. Which run is the Deck's to say: nothing runs while it is hidden, the timer and
// the watch run while its follower looks, and the display link runs only while something moves or cards wait.
import AppKit
import DeckWindow
import Foundation
import QuartzCore

@MainActor
final class Loops: NSObject {
    private weak var deck: WindowDeck?
    private var timer: Timer?
    private var link: CADisplayLink?
    private var mouseWatch: Any?
    private var observers: [(NotificationCenter, any NSObjectProtocol)] = []
    private var appearance: NSKeyValueObservation?

    init(deck: WindowDeck) {
        self.deck = deck
    }

    /// Starts and stops each loop as the Deck now needs it.
    func update() {
        guard let deck, deck.wantsLoops else { return stop() }
        if observers.isEmpty { listen() }
        let looking = deck.follower.rate != .off
        if looking, timer == nil {
            let timer = Timer(timeInterval: seconds(Follower.slowInterval), repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.deck?.tick() }
            }
            timer.tolerance = seconds(Follower.slowInterval) / 10
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if !looking, let timer {
            timer.invalidate()
            self.timer = nil
        }
        if looking, mouseWatch == nil {
            mouseWatch = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                MainActor.assumeIsolated { self?.deck?.mouseDown(at: NSEvent.mouseLocation) }
            }
        } else if !looking, let watch = mouseWatch {
            NSEvent.removeMonitor(watch)
            mouseWatch = nil
        }
        if link == nil, let view = deck.panel.contentView {
            let link = view.displayLink(target: self, selector: #selector(frame))
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        link?.isPaused = !deck.wantsFrames
    }

    @objc private func frame(_ link: CADisplayLink) {
        deck?.displayFrame()
    }

    /// Stops every loop and every watch.
    func stop() {
        timer?.invalidate()
        timer = nil
        link?.invalidate()
        link = nil
        if let watch = mouseWatch { NSEvent.removeMonitor(watch) }
        mouseWatch = nil
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        appearance = nil
    }

    /// The notices that may move the window or change the level, and those that change the look.
    private func listen() {
        let workspace = NSWorkspace.shared.notificationCenter
        let moves: [(NotificationCenter, Notification.Name)] = [
            (workspace, NSWorkspace.didActivateApplicationNotification),
            (workspace, NSWorkspace.didDeactivateApplicationNotification),
            (workspace, NSWorkspace.didHideApplicationNotification),
            (workspace, NSWorkspace.didUnhideApplicationNotification),
            (workspace, NSWorkspace.activeSpaceDidChangeNotification),
            (.default, NSApplication.didChangeScreenParametersNotification),
        ]
        for (center, name) in moves {
            observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.deck?.noticed() }
            }))
        }
        observers.append((workspace, workspace.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookChanged() }
        }))
        appearance = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.lookChanged() }
        }
    }

    private func lookChanged() {
        guard let deck else { return }
        Task { await deck.lookChanged() }
    }
}

private func seconds(_ duration: Duration) -> TimeInterval {
    Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
}
