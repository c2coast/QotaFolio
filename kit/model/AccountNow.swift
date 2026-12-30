import Foundation

/// Everything the app says of one account at one moment: where it stands, its newest reading with a
/// row for each limit and the week as the graph draws it, its plan, its money, and the menu bar's
/// part. The card, the menu bar, VoiceOver and `qota` lay it out, and none of them words a limit, a
/// number, a time or a reason of its own.
///
/// Kit builds it from the account, its readings, its newest asking and the time words, which carry
/// the moment, and always has an answer: an account that was never read has a standing too.
public struct AccountNow: Sendable {
    public let account: Account
    public let standing: Standing
    /// The newest reading at or before the moment. None before the first, and none when that reading
    /// holds no limit.
    public let reading: Read?
    /// The plan as the provider printed it, from the newest reading, whether or not it holds a limit.
    /// None when it named none.
    public let plan: String?
    /// The account's own money, in one sentence, from the newest reading, whether or not it holds a
    /// limit: "Extra usage £12.40 of £150.00 this month", "796 credits ($31.84)", "796 credits" or "No
    /// extra usage". None for an account that was never read.
    public let spend: String?
    public let menuBar: MenuBar
    /// The words at the moment, in which the note and the spoken sentence say a time.
    let words: TimeWords

    /// Where the account stands, as one closed list, so that no two flags can disagree.
    public enum Standing: Hashable, Sendable {
        /// Read, and nothing has failed since.
        case read
        /// Signed in and never read, and no asking has failed.
        case waiting
        /// Read, and the newest reading holds no limit: an account that runs on credits alone.
        case noLimit
        /// The newest asking brought no reading. The numbers, if there are any, are the last known.
        case failed(Failed)
        /// The account's sign-in no longer works, by the account's own status, with the newest asking
        /// when that failed. The numbers, if there are any, are the last known.
        case needsSignIn(Failed?)
    }

    /// The one thing a person can do about the standing, named by its action, as a step of the Health
    /// list is.
    public enum Step: Hashable, Sendable {
        case signIn, openSettings, askAgain
    }

    /// The one thing said of the account beside its name, as what a surface has to tell apart: that it is used
    /// up or that its line's limit runs out, or only how old its numbers are. A warning is drawn with more weight than a
    /// time.
    public enum Note: Hashable, Sendable {
        /// "Back at Thu 14:52", "Spent", or a line's "runs out Thu 20:00".
        case warning(String)
        /// "As of Thu 13:13".
        case readAt(String)

        public var words: String {
            switch self {
            case .warning(let words), .readAt(let words): words
            }
        }
    }

    /// The newest reading, which holds a limit: its time, its rows and its week, together.
    public struct Read: Sendable {
        public let at: Date
        /// That time in the time words, "Thu 23:45", as the card's "As of" says it.
        public let words: String
        /// One for each limit, never empty: the week first, then the model's week, then the rest in the
        /// reading's order, a limit of a kind the app does not know among them under its label.
        public let rows: [Row]
        public let week: Week
        /// Set while the account as a whole cannot be used.
        public let usedUp: UsedUp?
    }

    /// That nothing of the account can be used: a limit over every model, its week, its session or one of
    /// another length, reads 100 percent, and has not reset since.
    public struct UsedUp: Hashable, Sendable {
        /// The spent limit that resets last, which the account waits for.
        public let limit: Limit.Kind
        /// When it can be used again. None when the provider named no reset.
        public let back: ResetTime?
    }

    /// The newest asking, which ended in no reading: why, when, and the sentence that says both,
    /// "No reading at Thu 14:05. The provider could not be reached." The card shows it beside the
    /// last reading, or alone, and `qota` prints it.
    public struct Failed: Hashable, Sendable {
        public let reason: NoReading
        public let at: Date
        public let sentence: String

        public init(reason: NoReading, at: Date, sentence: String) {
            (self.reason, self.at, self.sentence) = (reason, at, sentence)
        }
    }

    /// One limit of the newest reading.
    public struct Row: Hashable, Sendable {
        public let limit: Limit.Kind
        /// "Weekly", "Fable", "Session", or the provider's own label.
        public let title: String
        public let state: State
        /// The row in one line, for VoiceOver and `qota`: "Weekly, 38% used, resets Fri 13:00, runs out
        /// around Thu 19:15."
        public let spoken: String

        public init(limit: Limit.Kind, title: String, state: State, spoken: String) {
            (self.limit, self.title, self.state, self.spoken) = (limit, title, state, spoken)
        }

        public enum State: Hashable, Sendable {
            /// As the newest reading read it.
            case read(Read)
            /// Its reset has passed since the newest reading. By the provider's rule it is back to
            /// zero, and nothing has been read of it since. The words: "reset Wed 21:00".
            case reset(at: ResetTime, words: String)
        }

        public struct Read: Hashable, Sendable {
            public let used: Percent
            public let level: Level
            /// The whole percent used, "38%".
            public let percent: String
            /// "resets Fri 13:00". None when the provider named no reset.
            public let resets: String?
            /// The verdict in a few words, "runs out around Thu 19:15", for the week and the model's
            /// week when the Engine speaks. None while it is silent, for a limit of any other
            /// period, and once the week has reset.
            public let verdict: String?
            /// The verdict that the limit runs out, at its shortest, "runs out Thu 19:15", for a card that has one
            /// line. None for every other verdict.
            public let runsOut: String?

            public init(used: Percent, level: Level, percent: String, resets: String?, verdict: String?, runsOut: String?) {
                (self.used, self.level, self.percent, self.resets) = (used, level, percent, resets)
                (self.verdict, self.runsOut) = (verdict, runsOut)
            }
        }
    }

    /// The week as the graph draws it, and the two sentences under it. With no picture, the first
    /// sentence says why, and there is no second.
    public struct Week: Sendable {
        /// None once the week has reset with nothing read since: nothing of the new week is known,
        /// and last week's is no longer true. None too when no reading carries the week with its
        /// reset.
        public let picture: WeekPicture?
        public let sentences: Sentences

        public init(picture: WeekPicture?, sentences: Sentences) {
            (self.picture, self.sentences) = (picture, sentences)
        }
    }

    /// The menu bar's part for the account: the week, or the first limit of an account with none,
    /// and why the newest asking brought no reading. An account that needs a sign-in, or has no
    /// numbers, says that alone. It never shows a limit of a kind the app does not know.
    public struct MenuBar: Hashable, Sendable {
        /// What the battery fills to. None for an account that needs a sign-in, with no numbers, or
        /// with only limits of kinds the app does not know: the outline alone.
        public let fill: Fill?
        /// What follows the account's name in the tooltip: "53% left this week".
        public let text: String
        /// What follows the account's name aloud: "53 percent left this week".
        public let spoken: String

        public init(fill: Fill?, text: String, spoken: String) {
            (self.fill, self.text, self.spoken) = (fill, text, spoken)
        }

        public struct Fill: Hashable, Sendable {
            public let limit: Limit.Kind
            /// The whole percent left, 0 to 100. All of it once the limit has reset with nothing
            /// read since.
            public let left: Int
            public let level: Level

            public init(limit: Limit.Kind, left: Int, level: Level) {
                (self.limit, self.left, self.level) = (limit, left, level)
            }
        }
    }
}
