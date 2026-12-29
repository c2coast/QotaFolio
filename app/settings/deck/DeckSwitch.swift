// The Deck's switch: the one place that says whether each session's Deck may be on screen, and the one place that
// tells when that changes. Settings' "Show the Deck over iTerm2" writes `wanted`, the default for every session, and
// `/deck` typed in a Claude Code session is a `press`, which turns that session's Deck against the default or back. So
// is the hide button on a Deck, which says what `/deck off` says.
// Kit's `DeckChoices` holds the two and their rule. Whoever shows the Decks listens to `changes()` and shows the Deck
// of a session only while the newest value says that it may.
//
// Both live in the app's defaults beside the other settings. The default is on until the person turns it off. A
// session's choice is kept by its process's stamp, so it holds through a restart of the app and never names another
// process. The choice of a process that ended matches nothing, and leaves the defaults at the next press.
//
// A lane's app runs a hub, so it would show a Deck on the person's screen: the lane's launch hands `allowedHere` false
// unless it asks, and then the app keeps no Deck and takes no press. This file knows no knob and no stage.
import Foundation
import Kit
import Observation

@MainActor @Observable
public final class DeckSwitch {
    public static let key = "settings.deck.showOverITerm2.v1"
    /// Each session against the default, as "<process id> <when it started, in microseconds since 1970>".
    public static let sessionsKey = "settings.deck.sessions.v1"

    /// Whether this launch may put a Deck on screen at all.
    public let allowedHere: Bool
    private var choices: DeckChoices
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let stamp: (Int32) -> ProcessStamp?
    @ObservationIgnored private var listeners: [UUID: AsyncStream<DeckChoices>.Continuation] = [:]

    /// `stamp` is the kernel's word on which process has an id now, or nil when none has it.
    public init(defaults: UserDefaults, allowedHere: Bool = true, stamp: @escaping (Int32) -> ProcessStamp?) {
        self.defaults = defaults
        self.allowedHere = allowedHere
        self.stamp = stamp
        choices = DeckChoices(byDefault: defaults.object(forKey: Self.key) as? Bool ?? true,
                              against: Set((defaults.stringArray(forKey: Self.sessionsKey) ?? []).compactMap(ProcessStamp.init(kept:))))
    }

    /// The default for every session, which the switch in Settings shows and sets. Setting it sets every session to it.
    public var wanted: Bool {
        get { choices.byDefault }
        set {
            defaults.set(newValue, forKey: Self.key)
            var next = choices
            next.set(byDefault: newValue)
            keep(next)
        }
    }

    /// Whether a Deck shows by default here: what he chose, and a lane's leave.
    public var isOn: Bool { choices.byDefault && allowedHere }

    /// Takes what a person typed after `/deck` in the session of this process, and returns the sentence he reads. The
    /// hide button on that session's Deck says `off`, and he reads no sentence: the Deck goes.
    public func press(_ word: DeckWord, for process: ProcessStamp) -> String {
        var next = choices
        next.keep { stamp($0.pid) == $0 }
        let said = next.take(word, for: process)
        keep(next)
        return said
    }

    /// The choices now, and then each change of them. The stream ends when its reader stops listening.
    public func changes() -> AsyncStream<DeckChoices> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<DeckChoices>.makeStream(bufferingPolicy: .bufferingNewest(1))
        listeners[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in self?.listeners[id] = nil }
        }
        continuation.yield(choices)
        return stream
    }

    private func keep(_ next: DeckChoices) {
        guard next != choices else { return }
        choices = next
        defaults.set(next.against.map(\.kept).sorted(), forKey: Self.sessionsKey)
        for listener in listeners.values { listener.yield(next) }
    }
}

private extension ProcessStamp {
    /// The stamp as the defaults keep it.
    var kept: String { "\(pid) \(started)" }

    /// Nil when the text is not a stamp's.
    init?(kept: String) {
        let parts = kept.split(separator: " ")
        guard parts.count == 2, let pid = Int32(parts[0]), let started = Int64(parts[1]) else { return nil }
        self.init(pid: pid, started: started)
    }
}
