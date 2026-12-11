#if DEBUG
// What a Debug lane tells `qfv deck` of its Decks, which a script outside the app cannot read: the decks the holder
// takes, and what each held Deck's page shows. A lane writes it only when its launch names a file, and a release
// holds none of it. It reads the holder and the pages, and changes nothing.
//
// Each line is one JSON object, with `t` in milliseconds since 1970:
// - `{"t":…, "kind":"start", "panes":true}`: the first line. `panes` says whether the app may read iTerm2's panes, which
//   a lane may when the terminal that started it may.
// - `{"t":…, "kind":"decks", "decks":[{"session":"…","cards":3}]}`: each value of every session's deck, before the
//   holder takes it. A session missing from a line has ended.
// - `{"t":…, "kind":"held", "decks":[{"window":…,"over":"pane","session":"…","frame":[x,y,w,h],"shown":true,
//   "cards":3,"key":false}]}`: ten times a second, every Deck the holder holds. `over` is `pane` for a Deck on its
//   session's pane and `window` for a Deck over its window. The frame has its origin at the bottom left of the
//   primary screen. `shown` says whether the panel is ordered in: a Deck whose pane is in a tab that is not selected
//   is held and out. `cards` is how many cards the page holds, or null before it answers. `reads` counts every read of
//   iTerm2 through the reader of panes since the app started: `focused`, of the focused pane at a post that says a
//   pane has the focus or at a first agent, and `panes`, of a Deck's pane or of the focused pane's lines, and `cpu`, the
//   seconds of CPU time that the app's threads spent inside those reads.
import DeckPanel
import DeckWindow
import Foundation
import ITerm2
import Kit
import Panes

@MainActor
public final class DeckReport {
    private let holder: DeckHolder
    private let file: FileHandle
    private var timer: Timer?
    private var asking = false

    /// Writes `file` anew, and then a line for each value and ten each second.
    public init?(holder: DeckHolder, file: URL) {
        guard FileManager.default.createFile(atPath: file.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: file) else { return nil }
        self.holder = holder
        self.file = handle
        write(["kind": "start", "panes": PaneAccess.isAllowed])
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The hub's decks, each written before it goes on to the holder.
    public func tee(_ decks: AsyncStream<[Deck]>) -> AsyncStream<[Deck]> {
        let (teed, next) = AsyncStream.makeStream(of: [Deck].self, bufferingPolicy: .bufferingNewest(1))
        Task { [weak self] in
            for await value in decks {
                self?.write(["kind": "decks", "decks": value.map { ["session": $0.session, "cards": $0.cards.cards.count] }])
                next.yield(value)
            }
            next.finish()
        }
        return teed
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func tick() {
        guard !asking else { return }
        asking = true
        let held = holder.held.values.sorted { ($0.window, $0.session) < ($1.window, $1.session) }
        Task {
            var decks: [[String: Any]] = []
            for kept in held {
                guard let deck = kept.deck as? WindowDeck else { continue }
                let count = try? await deck.host.ask("return document.querySelectorAll('[data-card]').length", as: Int.self)
                let frame = deck.frame
                decks.append(["window": kept.window.rawValue, "over": deck.pane == nil ? "window" : "pane",
                              "session": kept.session.rawValue,
                              "frame": [frame.minX, frame.minY, frame.width, frame.height], "shown": deck.isShown,
                              "cards": count.map { $0 as Any } ?? NSNull(), "key": deck.isKey])
            }
            let reads = holder.reads
            write(["kind": "held", "decks": decks, "reads": ["focused": reads.focused, "panes": reads.panes, "cpu": reads.cpu]])
            asking = false
        }
    }

    private func write(_ line: [String: Any]) {
        var line = line
        line["t"] = Int((Date().timeIntervalSince1970 * 1000).rounded())
        guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
        file.write(data + Data("\n".utf8))
    }
}
#endif
