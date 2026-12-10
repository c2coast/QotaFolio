import Foundation

// The names of cards and of the agents of a family. Cards are wide and say a name whole; an agent of a family
// sits in a line of its siblings and says a short name, the same at every height.

/// Names in order, with each name that appears more than once numbered in that order: `review (1)`, `review (2)`.
func numbered(_ names: [String]) -> [String] {
    let numbers = numbers(names)
    return zip(names, numbers).map { name, n in n.map { "\(name) (\($0))" } ?? name }
}

/// Each sibling's short name: its words without a leading verb, without the words that more than half of its
/// siblings share, and without small words, three at most. When nothing is left, its words without the verb
/// stay. Siblings whose short names come out equal are numbered in start order, `cart 1` and `cart 2`, whatever
/// their launches said: "Check the cart" and "Review the cart" are both `cart`.
func shortNames(_ names: [String]) -> [String] {
    let words = names.map { $0.replacing("’", with: "'").replacing(leadingVerb, with: "").split(separator: " ").map(String.init) }
    let n = words.count
    var shared: [String: Int] = [:]
    if n > 1 { for w in words { for word in Set(w.map(root)) { shared[word, default: 0] += 1 } } }
    let short = zip(words, names).map { w, name in
        let keep = w.filter { !small.contains($0.lowercased()) && !(n > 1 && 2 * shared[root($0), default: 0] > n) }
        // With nothing left, the words after the verb stay, and the small ones go if anything is left without them.
        let bare = w.filter { !small.contains($0.lowercased()) }
        let pick = (!keep.isEmpty ? keep : !bare.isEmpty ? bare : w).prefix(3).joined(separator: " ")
            .replacing(possessiveWord, with: "").replacing(trailingMarks, with: "").trimmingCharacters(in: .whitespaces)
        return pick.isEmpty ? name : pick
    }
    return zip(short, numbers(short)).map { name, k in k.map { "\(name) \($0)" } ?? name }
}

/// For each name, its number among the equal names before it and itself, from 1. Nil for a name said once.
private func numbers(_ names: [String]) -> [Int?] {
    let total = names.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
    var seen: [String: Int] = [:]
    return names.map { name in
        guard total[name, default: 0] > 1 else { return nil }
        seen[name, default: 0] += 1
        return seen[name]
    }
}

/// The verb a launch's description starts with, which says what kind of work it is and not which. The list is closed,
/// because the first word of a description is not always a verb. A word that is as often a noun there stays off it:
/// plan, profile, record, release, document, trace, wire, land, clean and research ("Release notes", "Profile page").
nonisolated(unsafe) private let leadingVerb = /^(?:check|checks|explore|read|find|map|review|verify|search|draft|probe|design director|run|write|fix|build|test|look|scan|audit|port|update|migrate|add|implement|refactor|rewrite|create|make|remove|delete|rename|move|investigate|debug|measure|compare|summarise|summarize|analyse|analyze|inspect|validate|prove|replay|generate|convert|merge|deploy)\b[:\s]*/.ignoresCase()

private let small: Set<String> = ["the", "a", "an", "and", "of", "for", "on", "in", "to", "its", "with", "·", "-", "—"]

/// A word as siblings share it: in lower case, without a possessive, punctuation or a plural's `s`.
private func root(_ word: String) -> String {
    word.lowercased().replacing(possessive, with: "").replacing(marks, with: "").replacing(plural, with: "")
}

// The patterns, each made once. A pattern written inside a function is made again at every call, and compiles its
// program again at its first match. A Regex compiles its program once and publishes it atomically, and these are
// never changed, so sharing them is safe; Regex is not Sendable, so Swift 6 needs nonisolated(unsafe) to share one.
nonisolated(unsafe) private let possessiveWord = /'s\b/.ignoresCase()
nonisolated(unsafe) private let trailingMarks = /[:,.;]+$/
nonisolated(unsafe) private let possessive = /['’]s$/
nonisolated(unsafe) private let marks = /[:,.;()]+/
nonisolated(unsafe) private let plural = /s$/
