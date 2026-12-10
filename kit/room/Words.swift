import Foundation

// The words that the `room` text and a card say alike, each in one place: what an agent is called, how full
// its context is, its model in the two forms the Room says it, and where a sentence ends. The `room` text then
// turns `<` and `>` away, because Claude reads it. A card does not, because the page draws text as text.

extension AgentSaid {
    /// What the agent is called: its name, else its description, else its type, on one line. Nil when it said
    /// none of the three. The `room` text then says its id's start, and a card says `agent`.
    var title: String? {
        [name, description, type].lazy.compactMap { $0.map(oneLine) }.first { !$0.isEmpty }
    }

    /// The model, as the `room` text says it and as a card says it.
    var modelName: ModelName? { model.map { ModelName(oneLine($0)) } }
}

extension AgentSaid.Context {
    /// How full the context is, in whole percent, rounded. Nil when the tokens or the window are not known.
    /// It may pass 100 when the window said is smaller than the one in use.
    var percent: Int? {
        guard let tokens, let window, window > 0 else { return nil }
        return Int((100 * Double(tokens) / Double(window)).rounded())
    }
}

/// A model as Claude Code names it, such as `claude-opus-5-5-20261001` or `claude-opus-5-5[1m]`.
nonisolated struct ModelName: Sendable {
    let id: String

    init(_ id: String) { self.id = id }

    /// `opus-5-5`: what the `room` text prints, because Claude reads the version. The `claude-` prefix, a
    /// `[1m]` suffix and a date of eight digits go.
    var short: String {
        var m = id
        if m.hasPrefix("claude-") { m.removeFirst(7) }
        if m.hasSuffix("[1m]") { m.removeLast(4) }
        if let dash = m.lastIndex(of: "-"), m[m.index(after: dash)...].count == 8, m[m.index(after: dash)...].allSatisfy(\.isNumber) {
            m = String(m[..<dash])
        }
        return m
    }

    /// `opus`: the family word a card shows, as a launch names a model. An id that is not Claude's stays as it is.
    var family: String {
        let bare = id.lowercased().replacing(bracketSuffix, with: "")
        return bare.firstMatch(of: claudeFamily).map { String($0.1) } ?? id
    }
}

/// The sentences of a text, on one line each. A sentence ends after `.`, `!` or `?`, or their full-width forms,
/// with a closing quote or bracket after it, where white space follows and the next word does not start in
/// lower case. It also ends after `。`, `！` or `？` that text follows with no space, as Chinese and Japanese write.
func sentences(_ text: String) -> [String] {
    let chars = Array(oneLine(text))
    var out: [String] = []
    var start = 0
    var i = 0
    func cut(_ end: Int, _ next: Int) {
        let sentence = String(chars[start..<end]).trimmingCharacters(in: .whitespaces)
        if !sentence.isEmpty { out.append(sentence) }
        start = next
    }
    while i < chars.count {
        let mark = chars[i]
        guard ".!?。！？".contains(mark) else { i += 1; continue }
        var end = i + 1
        if end < chars.count, "\"”’)]".contains(chars[end]) { end += 1 }
        if end < chars.count, chars[end] == " ", end + 1 < chars.count, !chars[end + 1].isLowercase {
            cut(end, end + 1)
            i = end + 1
        } else if "。！？".contains(mark), end == i + 1, end < chars.count, chars[end] != " " {
            cut(end, end)
            i = end
        } else {
            i = end
        }
    }
    cut(chars.count, chars.count)
    return out
}

/// A text on one line: each run of white space or control characters is one space, and none leads or trails.
func oneLine(_ text: String) -> String {
    text.split { $0.isWhitespace || $0.unicodeScalars.allSatisfy { $0.properties.generalCategory == .control } }
        .joined(separator: " ")
}

// The patterns, each made once. A pattern written inside a function is made again at every call, and compiles its
// program again at its first match. A Regex compiles its program once and publishes it atomically, and these are
// never changed, so sharing them is safe; Regex is not Sendable, so Swift 6 needs nonisolated(unsafe) to share one.
nonisolated(unsafe) private let bracketSuffix = /\[.*\]$/
nonisolated(unsafe) private let claudeFamily = /^claude-([a-z]+)-\d/
