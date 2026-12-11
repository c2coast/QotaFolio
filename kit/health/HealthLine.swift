import Foundation

/// One line of the Health list: one part of the product, what is true of it now, and the step a person takes when
/// it needs one. The app makes the list, one file for each part, and Kit writes its text once. Settings shows the
/// list, `qota doctor` prints the text, and the panel's first steps are the lines that need the person.
///
/// - `part`: which part of the product the line is about. The list is in the order of `Part`'s cases.
/// - `subject`: the account the line is about, where a part has a line for each account: its id, which names the
///   line and the account its step acts on, and its name, which the words use.
/// - `title`: the part's name as a person reads it, such as "Claude Code".
/// - `says`: what is true now, in a sentence, and a second where someone else's words say why.
/// - `state`: `ok` when the part works or is set up, `needsYou` when it waits for the person's step, `broken` when
///   it stopped working, and `off` when the part is switched off, by the person or by the build: nothing is wrong,
///   and nothing waits for the person.
/// - `step`: what the person does, when there is something to do. A line that is `ok` has none. A line that is `off`
///   may carry the step that switches the part on, which a view offers and the first steps may skip.
public nonisolated struct HealthLine: Equatable, Sendable, Identifiable {
    public enum Part: String, Sendable, CaseIterable {
        case app, accounts, claudeCode, deck, panes, updates, login, sessions
    }

    public enum State: String, Sendable {
        case ok, needsYou, broken, off
    }

    /// A step: the button that takes it, and the words a person reads beside the button. A view shows the words and
    /// a button named by the action. The text that `qota doctor` prints has no button, so it says where the button
    /// is first, in the action's `instruction`, and then the words. A step with no action is one the person takes
    /// somewhere else, as a file moved out of the way, so its words say all of it and a view shows no button.
    public struct Step: Equatable, Sendable {
        /// What a button for a step does, with its name on the screen and, for the terminal, where it is.
        public enum Action: String, Sendable, CaseIterable {
            case addAccount, signIn, connectClaudeCode, turnDeckOn, allowPanes, updateAutomatically, openAtLogin, openLoginItemsSettings

            /// The button's name: one to three words in Title Case, with "…" when it opens something.
            public var label: String {
                switch self {
                case .addAccount: "Add Account…"
                case .signIn: "Sign In…"
                case .connectClaudeCode: "Connect Claude Code"
                case .turnDeckOn, .updateAutomatically, .openAtLogin: "Turn On"
                case .allowPanes: "Allow…"
                case .openLoginItemsSettings: "Open Login Items…"
                }
            }

            /// Where the button is, as the terminal says it to a person who reads no screen, for a line about
            /// `subject`. Nil for the button that opens Login Items: the step's words say that, and the rest.
            public func instruction(subject: Subject?) -> String? {
                switch self {
                case .addAccount: "Open QotaFolio from the menu bar and add an account."
                case .signIn: "Sign in to \(subject?.name ?? "the account") again from QotaFolio's panel."
                case .connectClaudeCode: "Press Connect Claude Code in QotaFolio's Settings."
                case .turnDeckOn: "Turn on Show the Deck over iTerm2 in QotaFolio's Settings."
                case .updateAutomatically: "Turn on Update QotaFolio automatically in QotaFolio's Settings."
                case .openAtLogin: "Turn on Open QotaFolio at login in QotaFolio's Settings."
                case .allowPanes: "Press Allow… beside Reading iTerm2's panes in QotaFolio's Settings."
                case .openLoginItemsSettings: nil
                }
            }
        }

        public let action: Action?
        /// What the person reads beside the button, or, with no button, the whole step.
        public let words: String?

        /// A step a button takes, with the words a person needs beside it, when the button's name is not enough.
        public init(_ action: Action, words: String? = nil) {
            (self.action, self.words) = (action, words)
        }

        /// A step the person takes somewhere else: its words say all of it.
        public init(words: String) {
            (self.action, self.words) = (nil, words)
        }
    }

    /// The account a line is about, in a part that has a line for each account.
    public struct Subject: Equatable, Sendable {
        /// The account's own id, which names the line and the account its step acts on: two accounts may share a name.
        public let account: AccountID
        /// The name the person gave the account, which the words use.
        public let name: String

        public init(account: AccountID, name: String) {
            (self.account, self.name) = (account, name)
        }
    }

    public let part: Part
    public let subject: Subject?
    public let title: String
    public let says: String
    public let state: State
    public let step: Step?

    public var id: String { subject.map { "\(part.rawValue).\($0.account.rawValue)" } ?? part.rawValue }

    public init(part: Part, subject: Subject? = nil, title: String, says: String, state: State, step: Step? = nil) {
        (self.part, self.subject, self.title, self.says, self.state, self.step) = (part, subject, title, says, state, step)
    }
}
