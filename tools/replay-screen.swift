import AppKit
import DeckHost
import DeckPanel
import DeckProof
import DeckWindow
import Foundation
import ITerm2
import Kit

// tools/replay --over-iterm: a recording of the Room played into one real Deck over iTerm2's front window, with nothing
// else of the app. It puts the Deck on the screen, so it runs only at the owner's word. The script tools/replay says how.

@MainActor
enum OverITerm {
    /// The preferences the tool keeps the Deck's place in: a domain of its own, never the app's.
    static let domain = "net.c2coast.QotaFolio.dev.replay"

    static func run(_ recording: Recording, perf: Bool, hold: Double) async throws -> Bool {
        guard let front = WindowReader.iTerm2Front() else {
            print("replay: fail: iTerm2 has no window on screen.")
            return false
        }
        let preferences = UserDefaults(suiteName: domain)!
        let deck = WindowDeck(window: front.number, page: Proof.page, preferences: preferences)
        try await deck.load()
        deck.show()
        defer {
            let kept = DeckMemory(stored: preferences.data(forKey: DeckMemory.key))[.window]
            print("The Deck ended at \(describe(deck.frame)). Its kept place is \(kept.map { "\($0.dx),\($0.dy), \($0.width) by \($0.height)" } ?? "home").")
            deck.close()
        }
        print("The Deck is over iTerm2's window \(front.number.rawValue), at \(describe(front.bounds)) in the window list.")
        if perf { return try await time(recording, on: deck, seconds: hold) }
        try await play(recording, on: deck)
        print("All \(recording.count) posts are played. The Deck holds the last for \(Int(hold)) s: drag it, resize it from an edge or a corner, double-click it. Ctrl-C ends it sooner.")
        try await Task.sleep(for: .seconds(hold))
        print("replay: pass")
        return true
    }

    /// Offers the cards after each post, with the time between posts as it was recorded, two seconds at most.
    static func play(_ recording: Recording, on deck: WindowDeck) async throws {
        var last: Int64?
        for n in 1...recording.count {
            let at = recording.room(after: n).at
            if let last { try await Task.sleep(for: .milliseconds(max(0, min(at - last, 2000)))) }
            last = at
            deck.offer(recording.cards(after: n))
        }
    }

    /// Times one push to painted cards on the screen, then follows a drag of the iTerm2 window for `seconds`.
    static func time(_ recording: Recording, on deck: WindowDeck, seconds: Double) async throws -> Bool {
        let post = try recording.post(.busy)
        let cards = recording.cards(after: post)
        deck.offer(cards)
        try await Task.sleep(for: .seconds(1))
        let painted = try await paint(cards, on: deck.host)
        print("Drag the iTerm2 window by its title bar now, for a few seconds. Each display frame for \(Int(seconds)) s is read.")
        let samples = await Sampler(deck: deck).run(for: seconds)
        let followed = Sampler.report(samples)
        print(painted && followed ? "replay: pass" : "replay: fail: \([painted ? nil : "the paint", followed ? nil : "the following"].compactMap { $0 }.joined(separator: " and "))")
        return painted && followed
    }

    /// The marks the page takes of one push, each on the page's clock in milliseconds since 1970: the first change of
    /// the Deck's nodes, which comes as show ends, the start of the next frame, the end of that frame's rendering, and
    /// the start of the frame after it, by which the change is painted.
    struct Marks: Decodable {
        let changed, frame, rendered, next: Double
    }

    static let probe = """
        const now = () => performance.timeOrigin + performance.now();
        globalThis.painted = new Promise((resolve) => {
          const watch = new MutationObserver(() => {
            watch.disconnect();
            const changed = now();
            requestAnimationFrame(() => {
              const frame = now();
              const after = new MessageChannel();
              after.port1.onmessage = () => {
                const rendered = now();
                requestAnimationFrame(() => resolve({ changed, frame, rendered, next: now() }));
              };
              after.port2.postMessage(null);
            });
          });
          watch.observe(document.querySelector(".deck"), { subtree: true, childList: true, attributes: true, characterData: true });
        });
        """

    /// 200 pushes after 10 untimed, each changing every card's percent, through `DeckHost.show`, which the Deck's push
    /// calls. The Deck's own push, newest wins and one in flight on the display link, is not in the time. The paint
    /// ends where the page's rendering update ends, which is before the system composites the frame on the screen.
    static func paint(_ cards: Kit.Cards, on host: DeckHost) async throws -> Bool {
        let frames = try changed(cards, count: 210)
        var work: [Double] = [], bridge: [Double] = [], wait: [Double] = [], render: [Double] = [], whole: [Double] = []
        for (k, frame) in frames.enumerated() {
            try await host.run(probe)
            let start = Date().timeIntervalSince1970 * 1000
            try await host.show(frame)
            let back = Date().timeIntervalSince1970 * 1000
            let marks: Marks = try await host.ask("return await painted")
            guard k >= 10 else { continue }
            bridge.append(back - start)
            work.append(max(0, marks.changed - start) + (marks.rendered - marks.frame))
            wait.append(marks.frame - marks.changed)
            render.append(marks.rendered - marks.frame)
            whole.append(marks.next - start)
        }
        let ms = { (samples: [Double], p: Double) in String(format: "%.2f ms", percentile(samples, p)) }
        print("\(cards.cards.count) cards, \(work.count) pushes on the screen, each changing every card. The page's clock steps in whole milliseconds.")
        print("show across the bridge: median \(ms(bridge, 0.5)), 95th percentile \(ms(bridge, 0.95)).")
        print("The frame's rendering of the change: median \(ms(render, 0.5)), 95th percentile \(ms(render, 0.95)).")
        print("Waiting for the frame, which is the display's cadence and not the push's work: median \(ms(wait, 0.5)), 95th percentile \(ms(wait, 0.95)).")
        print("From the push to the frame after the painted one: median \(ms(whole, 0.5)), 95th percentile \(ms(whole, 0.95)).")
        let passes = percentile(work, 0.95) <= Timing.budget
        print("One push to painted cards, its work without the wait for the frame: median \(ms(work, 0.5)), 95th percentile \(ms(work, 0.95)).")
        let budget = String(format: "%.2f ms", Timing.budget)
        print(passes ? "paint: pass: \(ms(work, 0.95)) is within \(budget)" : "paint: fail: \(ms(work, 0.95)) is over \(budget)")
        return passes
    }

    /// The cards as JSON, once for each push, every card's percent moved on by the push's number.
    static func changed(_ cards: Kit.Cards, count: Int) throws -> [String] {
        guard let base = try JSONSerialization.jsonObject(with: Data(cards.json().utf8)) as? [String: Any],
              let list = base["cards"] as? [[String: Any]] else { return [] }
        return try (0..<count).map { k in
            let moved = list.enumerated().map { j, card -> [String: Any] in
                var card = card
                let percent = ((card["context"] as? [String: Any])?["percent"] as? Int ?? 0) + k + j
                let shown = percent % 100
                card["context"] = ["percent": shown, "band": shown <= 49 ? "plenty" : shown <= 79 ? "low" : "nearlyGone"]
                return card
            }
            return String(decoding: try JSONSerialization.data(withJSONObject: ["cards": moved], options: [.sortedKeys]), as: UTF8.self)
        }
    }

    static func percentile(_ samples: [Double], _ p: Double) -> Double {
        let sorted = samples.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[min(sorted.count - 1, Int((p * Double(sorted.count)).rounded(.up)) - 1)]
    }

    static func describe(_ frame: CGRect) -> String {
        "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width)) by \(Int(frame.height))"
    }
}

/// Reads the iTerm2 window's frame and the Deck's on each display frame, on a display link of its own.
@MainActor
final class Sampler: NSObject {
    struct Sample {
        let ms: Double
        let window: CGRect?
        let deck: CGRect
        let mouseDown: Bool
    }

    private let deck: WindowDeck
    private var samples: [Sample] = []
    private var start = 0.0

    init(deck: WindowDeck) {
        self.deck = deck
    }

    func run(for seconds: Double) async -> [Sample] {
        guard let link = NSScreen.main?.displayLink(target: self, selector: #selector(frame(_:))) else { return [] }
        start = Date().timeIntervalSince1970 * 1000
        link.add(to: .main, forMode: .common)
        try? await Task.sleep(for: .seconds(seconds))
        link.invalidate()
        return samples
    }

    @objc private func frame(_ link: CADisplayLink) {
        let height = NSScreen.screens.first?.frame.height ?? 0
        let window = WindowReader.onScreen().first { $0.number == deck.window }?.cocoaFrame(primaryHeight: height)
        samples.append(Sample(ms: Date().timeIntervalSince1970 * 1000 - start, window: window, deck: deck.frame, mouseDown: NSEvent.pressedMouseButtons & 1 != 0))
    }

    /// Prints each frame in which the window or the Deck moved, whether the window list gave the window's frame live
    /// while the mouse was down, and how many frames the Deck lagged each move of the window. It passes when the
    /// window moved, the list gave live bounds, and the Deck lagged 2 frames or less at the 95th percentile.
    static func report(_ samples: [Sample]) -> Bool {
        guard let first = samples.first(where: { $0.window != nil }), let origin = first.window?.origin else {
            print("follow: fail: the window was not on screen.")
            return false
        }
        let offset = CGPoint(x: first.deck.minX - origin.x, y: first.deck.minY - origin.y)
        var lags: [Double] = []
        for (i, sample) in samples.enumerated() where i > 0 {
            let before = samples[i - 1]
            guard sample.window != before.window || sample.deck != before.deck else { continue }
            print(String(format: "frame %d at %.1f ms%@: window %@, Deck %@", i, sample.ms, sample.mouseDown ? ", mouse down" : "",
                         sample.window.map(OverITerm.describe) ?? "gone", OverITerm.describe(sample.deck)))
            guard let window = sample.window, window.origin != before.window?.origin else { continue }
            // Caught when the Deck stands at this frame of the window or at a later one, so a frame the Deck skipped
            // because the window had moved on again counts at the frame it reached.
            let caught = samples[i...].indices.first { j in
                samples[i...j].contains { k in
                    guard let at = k.window else { return false }
                    return abs(samples[j].deck.minX - at.minX - offset.x) < 0.5 && abs(samples[j].deck.minY - at.minY - offset.y) < 0.5
                }
            }
            lags.append(caught.map { Double($0 - i) } ?? .infinity)
        }
        let live = Set(samples.filter(\.mouseDown).compactMap { $0.window.map { "\($0)" } }).count
        print("While the mouse was down the window list gave \(live) different frames of the window: \(live > 2 ? "live bounds" : "no live bounds, or no drag").")
        guard !lags.isEmpty else {
            print("follow: fail: the window did not move. Drag it by its title bar while the frames are read.")
            return false
        }
        // Without live bounds the Deck can only jump at the drop, and the lag says nothing of a drag.
        guard live > 2 else {
            print("follow: fail: the window list gave no live bounds during the drag, so the Deck cannot follow it.")
            return false
        }
        let p95 = OverITerm.percentile(lags, 0.95)
        print("The window moved in \(lags.count) frames. The Deck caught up in: median \(OverITerm.percentile(lags, 0.5)) frames, 95th percentile \(p95), most \(lags.max() ?? 0).")
        print(p95 <= 2 ? "follow: pass: \(p95) frames is within 2" : "follow: fail: \(p95) frames is over 2, or the Deck never caught up")
        return p95 <= 2
    }
}
