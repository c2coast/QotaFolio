import Foundation

/// The cards of one session's room at one moment: what the Deck's page draws. `Room.cards(for:at:)` makes them.
/// Kit says what a card says; the page only fits it and draws it, so every rule about meaning is here and every
/// rule about the width of text is the page's. Nothing in it goes stale between two pushes: no clock, no "ago".
/// These are the Deck's cards. The panel's cards are accounts, and one of them is called an account's card.
///
/// The page reads it as JSON, `json()`, whose keys are sorted, so the same cards are the same bytes. A field
/// whose value is not known is left out; a list or a flag is always written. The JSON, field by field:
///
/// - `cards`: one card for each agent the session's main loop launched, in the order they started. The main
///   session has no card. An agent that ended stays until the Room lets it go, ten minutes after it ended.
///
/// A card:
/// - `key`: the agent, the same in every push while it is in the room: `<session id>/<agent id>`.
/// - `name`: its name, else its description, else its type, else `agent`. Two cards with one name are
///   numbered in start order, `review (1)` and `review (2)`.
/// - `rightToLeft`: true when the name is written right to left.
/// - `model`: the family word, `opus` for `claude-opus-5-5-20261001`. An id that is not Claude's stays as it
///   is, and an unknown model is `model unknown`.
/// - `effort`: such as `high`. Left out when not known.
/// - `context`: `{percent, band}`. `percent` is a whole number, rounded, and may pass 100 when the window said
///   is too small. `band` comes from that shown number: `plenty` to 49, `low` from 50 to 79, `nearlyGone` from
///   80. Left out when the tokens or the window are not known.
/// - `state`: `working`, `idle` (its turn ended and none of its own agents is at work), `finished`, `failed` or
///   `stopped` (stopped by hand).
/// - `failure`: only when `failed` or `stopped`: `{word, reason}`. `word` is `Failed` or `Stopped`. `reason` is
///   the failure in the agent's words, and is left out when it is not known yet and always for `Stopped`.
/// - `transcript`: its units, oldest first. See below.
/// - `family`: its own agents, when it launched any. See below.
///
/// A family, the bottom part of a card:
/// - `model`, `effort`: the label most of the family runs on, said once. A tie goes to the one that started first.
/// - `agents`: each of its agents that has not finished, in start order, in whatever state: at work, idle, failed or stopped.
/// - `finished`: how many of its agents finished. They take no place of their own.
///
/// An agent of a family:
/// - `key`, `rightToLeft`, `context`, `state`, `failure`, `family`: as a card's.
/// - `name`: a short name, the same at every height: the launch's words without a leading verb, the words
///   that more than half of its siblings share and the small words, three words at most. When that leaves
///   nothing, the words after the verb stay, without their small words. Siblings whose short names come out
///   equal are numbered in start order, `cart 1` and `cart 2`, whatever their launches said.
/// - `model`, `effort`: only when its label is not the family's.
/// - `newest`: its newest unit, as its card would end with. Left out when it has none.
///
/// A unit, by `kind`:
/// - `prose`: a block the agent wrote. `sentences`, whole, in order; markdown is plain text, and a table's
///   cells are joined by ` · `. `newest` is true only on the newest block of prose. A block still being written
///   is its last sentences, from the first whole one.
/// - `action`: a tool it ran, or runs. `verb`: `$` for a shell command, `Launched` for its launches, the
///   server's name for an MCP tool, else the tool's name. `object`, left out when none, is one of `{path}`, which the
///   page cuts in the middle; `{command}`, a raw command on one line; `{text}`; or `{files}`, the names a run of
///   one tool touched. The page cuts a command and a text at the end. `result`, left out when it says nothing: a count such as `12 lines`, or
///   a failure such as `exit 1`. `failed` marks a failure. `count` is how many times it ran in a row, shown as
///   `×n` above 1. `running` is true while it runs.
/// - `notice`: something that came to the agent: a message, an agent of its own that ended, a command that
///   finished, a compaction. `text`, and `count`, how many times it came; it sits where it came last.
public nonisolated struct Cards: Encodable, Equatable, Sendable {
    public let cards: [Card]

    /// The cards as the page reads them: JSON with sorted keys, on one line unless `pretty`.
    public func json(pretty: Bool = false) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = pretty ? [.sortedKeys, .withoutEscapingSlashes, .prettyPrinted] : [.sortedKeys, .withoutEscapingSlashes]
        // Every field is a string, a whole number, a flag or a list of them, which always encode.
        return String(decoding: try! encoder.encode(self), as: UTF8.self)
    }
}

/// One agent the session's main loop launched, and its own agents inside it.
public nonisolated struct Card: Equatable, Sendable {
    public let key: String
    public let name: String
    public let label: Label
    public let context: ContextLevel?
    public let state: State
    public let transcript: [TranscriptUnit]
    public let family: Family?
}

/// The agents an agent launched.
public nonisolated struct Family: Equatable, Sendable {
    public let label: Label
    public let agents: [Member]
    public let finished: Int
}

/// One agent of a family, said shortly.
public nonisolated struct Member: Equatable, Sendable {
    public let key: String
    public let name: String
    /// Nil when it runs on the family's label.
    public let label: Label?
    public let context: ContextLevel?
    public let state: State
    public let newest: TranscriptUnit?
    public let family: Family?
}

/// A model and an effort, as a card says them.
public nonisolated struct Label: Hashable, Sendable {
    public let model: String
    public let effort: String?

    public init(_ model: String, _ effort: String?) {
        (self.model, self.effort) = (model, effort)
    }
}

public nonisolated struct ContextLevel: Encodable, Equatable, Sendable {
    public let percent: Int
    public let band: Level

    public init(percent: Int, band: Level) {
        (self.percent, self.band) = (percent, band)
    }

    /// The band comes from the shown number, so a card never shows 49% in the colour of 50%.
    init(shown percent: Int) {
        self.init(percent: percent, band: Level(remainingPercent: 100 - percent))
    }
}

public nonisolated enum State: Equatable, Sendable {
    case working, idle, finished
    /// The reason is nil until the agent's failure has been said.
    case failed(reason: String?)
    case stopped

    var word: String {
        switch self {
        case .working: "working"
        case .idle: "idle"
        case .finished: "finished"
        case .failed: "failed"
        case .stopped: "stopped"
        }
    }
}

public nonisolated enum TranscriptUnit: Equatable, Sendable {
    case prose(sentences: [String], newest: Bool)
    case action(Action)
    case notice(text: String, count: Int)
}

public nonisolated struct Action: Equatable, Sendable {
    public var verb: String
    public var object: Object?
    public var result: String?
    public var failed: Bool
    public var count: Int
    public var running: Bool

    public init(_ verb: String, _ object: Object? = nil, result: String? = nil, failed: Bool = false, count: Int = 1, running: Bool = false) {
        (self.verb, self.object, self.result, self.failed, self.count, self.running) = (verb, object, result, failed, count, running)
    }
}

/// What an action touched, by how the page may cut it.
public nonisolated enum Object: Equatable, Sendable {
    case path(String)
    case command(String)
    case text(String)
    case files([String])
}

// MARK: - The JSON

private nonisolated struct Key: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.init(stringValue) }
    init?(intValue: Int) { nil }
}

private extension KeyedEncodingContainer<Key> {
    mutating func put(_ value: some Encodable, _ name: String) throws { try encode(value, forKey: Key(name)) }
    mutating func maybe(_ value: (some Encodable)?, _ name: String) throws { try encodeIfPresent(value, forKey: Key(name)) }

    /// The fields an agent has as a card and as a member of a family alike.
    mutating func agent(key: String, name: String, label: Label?, context: ContextLevel?, state: State, family: Family?) throws {
        try put(key, "key")
        try put(name, "name")
        try put(rightToLeft(name), "rightToLeft")
        try maybe(label?.model, "model")
        try maybe(label?.effort, "effort")
        try maybe(context, "context")
        try put(state.word, "state")
        switch state {
        case .failed(let reason):
            var failure = nestedContainer(keyedBy: Key.self, forKey: Key("failure"))
            try failure.put("Failed", "word")
            try failure.maybe(reason, "reason")
        case .stopped:
            var failure = nestedContainer(keyedBy: Key.self, forKey: Key("failure"))
            try failure.put("Stopped", "word")
        case .working, .idle, .finished: break
        }
        try maybe(family, "family")
    }
}

extension Card: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.agent(key: key, name: name, label: label, context: context, state: state, family: family)
        try c.put(transcript, "transcript")
    }
}

extension Member: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.agent(key: key, name: name, label: label, context: context, state: state, family: family)
        try c.maybe(newest, "newest")
    }
}

extension Family: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.put(label.model, "model")
        try c.maybe(label.effort, "effort")
        try c.put(agents, "agents")
        try c.put(finished, "finished")
    }
}

extension TranscriptUnit: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .prose(let sentences, let newest):
            try c.put("prose", "kind")
            try c.put(sentences, "sentences")
            try c.put(newest, "newest")
        case .action(let a):
            try c.put("action", "kind")
            try c.put(a.verb, "verb")
            try c.maybe(a.object, "object")
            try c.maybe(a.result, "result")
            try c.put(a.failed, "failed")
            try c.put(a.count, "count")
            try c.put(a.running, "running")
        case .notice(let text, let count):
            try c.put("notice", "kind")
            try c.put(text, "text")
            try c.put(count, "count")
        }
    }
}

extension Object: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .path(let s): try c.put(s, "path")
        case .command(let s): try c.put(s, "command")
        case .text(let s): try c.put(s, "text")
        case .files(let names): try c.put(names, "files")
        }
    }
}

extension Level: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .plenty: try c.encode("plenty")
        case .low: try c.encode("low")
        case .nearlyGone: try c.encode("nearlyGone")
        }
    }
}

/// True when more of a text's letters are written right to left than left to right: Hebrew, Arabic and their
/// kin against Latin, Greek, Cyrillic, kana, Chinese and Korean.
func rightToLeft(_ text: String) -> Bool {
    var rtl = 0, ltr = 0
    for s in text.unicodeScalars {
        switch s.value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF: rtl += 1
        case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x370...0x52F, 0x3040...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7AF: ltr += 1
        default: break
        }
    }
    return rtl > ltr
}
