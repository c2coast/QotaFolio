import Foundation

/// One line of the Health list: one part of the product, what is true of it now, and the step a person takes when
/// it needs one. The app makes the list, one file for each part, and Kit writes its text once. Settings shows the
/// list, `qota doctor` prints the text, and the panel's first steps are the lines that need the person.
///
/// - `part`: which part of the product the line is about. The list is in the order of `Part`'s cases.
/// - `subject`: what the line is about within its part, as an account's name, where a part has a line for each.
/// - `title`: the part's name as a person reads it, such as "Claude Code".
/// - `says`: what is true now, as one sentence.
/// - `state`: `ok` when the part works or is set up, `needsYou` when it waits for the person's step, `broken` when
///   it stopped working, and `off` when the part is switched off or was never switched on: nothing is wrong, and
///   nothing waits for the person, who may have switched it off on purpose.
/// - `step`: what the person does, when there is something to do. A line that is `ok` has none. A line that is `off`
///   may carry the step that switches the part on, which a view offers and the first steps may skip.
public nonisolated struct HealthLine: Equatable, Sendable, Identifiable {
    public enum Part: String, Sendable, CaseIterable {
        case app, accounts, claudeCode, deck, panes, login, sessions
    }

    public enum State: String, Sendable {
        case ok, needsYou, broken, off
    }

    /// A step: its words, and what a button for it does. A step with no `action` is one the person takes
    /// somewhere else, as a command typed into Claude Code, so a view shows its words with no button.
    public struct Step: Equatable, Sendable {
        public enum Action: String, Sendable {
            case addAccount, signIn, connectClaudeCode, turnDeckOn, allowPanes, openAccessSettings, openAtLogin, openLoginItemsSettings
        }

        public let words: String
        public let action: Action?

        public init(words: String, action: Action? = nil) {
            (self.words, self.action) = (words, action)
        }
    }

    public let part: Part
    public let subject: String?
    public let title: String
    public let says: String
    public let state: State
    public let step: Step?

    public var id: String { subject.map { "\(part.rawValue).\($0)" } ?? part.rawValue }

    public init(part: Part, subject: String? = nil, title: String, says: String, state: State, step: Step? = nil) {
        (self.part, self.subject, self.title, self.says, self.state, self.step) = (part, subject, title, says, state, step)
    }
}
