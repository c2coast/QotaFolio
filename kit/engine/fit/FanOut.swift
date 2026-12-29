import Foundation

/// A launch of agents that Claude has in mind: groups of agents of one model at one effort. It is the question that
/// `FitText` answers with the share of each account's limits that the launch takes.
///
/// Claude gives it as the `agents` input of the `usage` tool. The mod hands it to `qota usage` as words, and a person
/// can type the same words. A group is three words or four, and the groups follow each other:
///
///     qota usage 6 opus high 60 4 sonnet medium
///
/// The fourth word is a group's minutes. A number with a word after it that is no number is the count of the next group,
/// so the words read one way only. Capitals and commas make no difference.
public struct FanOut: Sendable, Equatable {
    /// At least one, in the order given.
    public let groups: [Group]

    /// Agents of one model at one effort.
    public struct Group: Sendable, Equatable {
        /// 1 to `most`.
        public let count: Int
        public let family: Family
        public let effort: Effort
        /// How long an agent of the group is expected to run, when the launch names a length: 1 to `most`. It only
        /// chooses which past agents the group is judged by, and nothing is multiplied by it.
        public let minutes: Int?

        public init(count: Int, family: Family, effort: Effort, minutes: Int?) {
            (self.count, self.family, self.effort, self.minutes) = (count, family, effort, minutes)
        }
    }

    /// A model as a launch names it. It covers every version of the model on record.
    public enum Family: String, Sendable, CaseIterable {
        case fable, opus, sonnet, haiku
    }

    /// An effort as a launch names it, and as Claude Code says the effort of an agent that ran.
    public enum Effort: String, Sendable, CaseIterable {
        case low, medium, high, xhigh, max
    }

    /// The largest count of a group, and its longest length in minutes: about a week.
    public static let most = 10_000

    public init(groups: [Group]) {
        precondition(!groups.isEmpty, "a launch has at least one group")
        self.groups = groups
    }

    /// Why words are not a launch, in one line.
    public struct Unreadable: Error, Equatable, CustomStringConvertible {
        public let description: String
    }

    /// The launch that the words name.
    public init(words: [String]) throws(Unreadable) {
        let words = words.flatMap { $0.lowercased().split { $0 == "," || $0.isWhitespace } }.map(String.init)
        var next = 0
        func take<Value>(_ what: String, _ read: (String) -> Value?) throws(Unreadable) -> Value {
            let word = next < words.count ? words[next] : nil
            guard let word, let value = read(word) else {
                throw Unreadable(description: (word.map { "\"\($0)\" is not" } ?? "the words end before") + " \(what). \(Self.form)")
            }
            next += 1
            return value
        }
        func number(_ word: String) -> Int? { Int(word).flatMap { 1...Self.most ~= $0 ? $0 : nil } }

        var groups: [Group] = []
        repeat {
            let count = try take("a count from 1 to \(Self.most)", number)
            let family = try take("a model", Family.init(rawValue:))
            let effort = try take("an effort", Effort.init(rawValue:))
            let opensNext = next + 1 < words.count && Int(words[next + 1]) == nil
            let minutes = next == words.count || opensNext ? nil : try take("a length in minutes from 1 to \(Self.most)", number)
            groups.append(Group(count: count, family: family, effort: effort, minutes: minutes))
        } while next < words.count
        self.groups = groups
    }

    static let form = "A group of agents is a count, a model (\(names(Family.self))), an effort (\(names(Effort.self))) and, when a length is known, "
        + "its minutes, such as 6 opus high 60."

    private static func names<Word: CaseIterable & RawRepresentable>(_: Word.Type) -> String where Word.RawValue == String {
        Word.allCases.map(\.rawValue).joined(separator: ", ")
    }
}
