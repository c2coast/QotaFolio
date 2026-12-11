import CoreGraphics
import Foundation

// tools/replay --over-iterm --perf: what the frames of a drag say. Pure: it reads the samples the display link took and
// reaches no window and no clock, so `tools/replay --read-frames <file.json>` plays any frames through it with no
// screen. It keeps three findings apart: nobody dragged the iTerm2 window, which is no failure of the product; the
// window list gave no live bounds, which is the product's premise failing; and a real drag, with its lag.

/// One display frame: where the iTerm2 window and the Deck were, and the mouse. Every point has its origin at the
/// bottom left of the primary screen.
struct DragSample: Codable {
    let ms: Double
    let window: CGRect?
    let deck: CGRect
    let mouseDown: Bool
    let mouse: CGPoint
}

/// What a run of frames showed of the drag.
struct DragReading {
    enum Finding: Equatable {
        /// The window list never gave the iTerm2 window.
        case notOnScreen
        /// Nobody dragged the iTerm2 window: no press began in its title bar, or one did and the window never moved.
        /// Not a failure of the product.
        case notTried
        /// A press began in the title bar, the window ended elsewhere, and the list gave no moving frame while the
        /// mouse was down. The premise, that the list gives live bounds, is false.
        case noLiveBounds
        /// The list gave live bounds. `p95` is the Deck's lag in frames at the 95th percentile.
        case followed(p95: Double)
    }

    var finding: Finding
    var lines: [String]
}

enum Drag {
    /// The height of iTerm2's title bar, in points, which a press must begin in to drag the window by it.
    static let titleBar = 28.0
    /// The most frames the Deck may lag a move of the window, at the 95th percentile.
    static let allowed = 2.0
    /// How long after the mouse went up the Deck's distance from its place is read.
    static let settleMs = 100.0
    /// The different frames of the window that the list must give while the mouse is down to be live.
    static let liveFrames = 3

    /// Where a press began.
    enum Place: String {
        case titleBar = "in the iTerm2 window's title bar"
        case deck = "on the Deck"
        case window = "in the iTerm2 window, below its title bar"
        case elsewhere = "outside both"
    }

    /// The place of a press at frame `i`, judged by the frames before it, since either may move in the press's own frame.
    static func place(of i: Int, in samples: [DragSample]) -> Place {
        let before = samples[max(0, i - 1)]
        let mouse = samples[i].mouse
        if before.deck.contains(mouse) { return .deck }
        guard let window = before.window ?? samples[i].window, window.contains(mouse) else { return .elsewhere }
        return mouse.y >= window.maxY - titleBar ? .titleBar : .window
    }

    static func read(_ samples: [DragSample], frames: Bool) -> DragReading {
        guard let first = samples.first(where: { $0.window != nil }), let start = first.window,
              let last = samples.last(where: { $0.window != nil }), let end = last.window else {
            return DragReading(finding: .notOnScreen, lines: ["follow: fail: the iTerm2 window was not on screen."])
        }
        var lines: [String] = []
        let offset = CGPoint(x: first.deck.minX - start.minX, y: first.deck.minY - start.minY)
        var lags: [Double] = []
        for (i, sample) in samples.enumerated() where i > 0 {
            let before = samples[i - 1]
            guard sample.window != before.window || sample.deck != before.deck else { continue }
            if frames {
                lines.append(String(format: "frame %d at %.1f ms%@: window %@, Deck %@", i, sample.ms, sample.mouseDown ? ", mouse down" : "",
                                    sample.window.map(describe) ?? "gone", describe(sample.deck)))
            }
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

        let presses = samples.indices.filter { samples[$0].mouseDown && ($0 == 0 || !samples[$0 - 1].mouseDown) }
        let places = presses.map { place(of: $0, in: samples) }
        let titled = places.filter { $0 == .titleBar }.count
        let live = Set(samples.filter(\.mouseDown).compactMap { $0.window.map { "\($0)" } }).count
        let moved = start != end
        let spots = [Place.titleBar, .deck, .window, .elsewhere].compactMap { p in
            places.contains(p) ? "\(places.filter { $0 == p }.count) \(p.rawValue)" : nil
        }
        lines.append("The mouse went down in \(presses.count) presses: \(spots.isEmpty ? "never" : spots.joined(separator: ", ")).")
        lines.append("The iTerm2 window's frame was \(describe(start)) at the start and \(describe(end)) at the end. While the mouse was down the window list gave \(live) different frames of it.")

        guard titled > 0 else {
            lines.append("follow: not tried: no press began in the iTerm2 window's title bar, so nobody dragged the window. This is not a failure of the product.")
            return DragReading(finding: .notTried, lines: lines)
        }
        guard live >= liveFrames else {
            if moved {
                lines.append("follow: fail: no live bounds: a press began in the title bar and the window ended elsewhere, but the window list gave it no moving frame while the mouse was down. The Deck cannot follow a drag.")
                return DragReading(finding: .noLiveBounds, lines: lines)
            }
            lines.append("follow: not tried: a press began in the title bar and the window did not move, so it was not dragged. This is not a failure of the product.")
            return DragReading(finding: .notTried, lines: lines)
        }

        let p95 = percentile(lags, 0.95)
        lines.append("The window moved in \(lags.count) frames. The Deck caught up in: median \(percentile(lags, 0.5)) frames, 95th percentile \(p95), most \(lags.max() ?? 0).")
        if let release = samples.indices.last(where: { !samples[$0].mouseDown && $0 > 0 && samples[$0 - 1].mouseDown }) {
            let at = samples[release].ms + settleMs
            if let j = samples.firstIndex(where: { $0.ms >= at }), let window = samples[j].window {
                let off = hypot(samples[j].deck.minX - window.minX - offset.x, samples[j].deck.minY - window.minY - offset.y)
                lines.append(String(format: "%.0f ms after the mouse went up the Deck was %.1f points from its place.", samples[j].ms - samples[release].ms, off))
            } else {
                lines.append("The frames ended before \(Int(settleMs)) ms after the mouse went up.")
            }
        }
        lines.append(p95 <= allowed ? "follow: pass: \(p95) frames is within \(Int(allowed))" : "follow: fail: \(p95) frames is over \(Int(allowed)), or the Deck never caught up")
        return DragReading(finding: .followed(p95: p95), lines: lines)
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
