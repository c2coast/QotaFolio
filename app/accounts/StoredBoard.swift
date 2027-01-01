import Foundation
import Kit
import Store

/// What the drawing board asks the store, read once for one call of `qota board` or `qota usage --workflow`: the person's own record
/// for the prices of a drawing, and what a launch of agents takes, which it asks for the agents of a workflow's script.
public nonisolated struct StoredBoard: Sendable {
    private let kept: StoredUsage
    private let hidden: Set<AccountID>
    private let week: SessionWeek?
    private let words: TimeWords

    /// Nil when there is no store yet, when it cannot be read and when it holds no accounts. The board then prices with
    /// everybody's rates, and says that no figure is a share of a week.
    public init?(readingOnly store: URL, hiding hidden: Set<AccountID>, sessionWeek week: SessionWeek?, words: TimeWords) async {
        guard let kept = try? await StoredUsage(readingOnly: store, workSince: words.now.addingTimeInterval(-WorkRecord.window), turns: true),
              kept.work != nil else { return nil }
        (self.kept, self.hidden, self.week, self.words) = (kept, hidden, week, words)
    }

    /// `BoardRecord` as JSON.
    public var record: String? {
        kept.work.flatMap { work in
            try? BoardRecord(runs: kept.runs, work: work, accounts: kept.visible(hiding: hidden), hidden: kept.hidden(hidden),
                             readings: kept.readings, sessionWeek: week, now: words.now).json
        }
    }

    /// What `qota usage` prints for a launch in the same words, or nil when they are none.
    @Sendable public func takes(_ launch: [String]) -> String? {
        guard let work = kept.work, let launch = try? FanOut(words: launch) else { return nil }
        return FitText.text(launch, kept.visible(hiding: hidden), hidden: kept.hidden(hidden), readings: kept.readings,
                            askings: kept.askings, record: work, words: words, sessionWeek: week)
    }
}
