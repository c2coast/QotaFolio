import Foundation

/// What the record holds when an estimate is asked for, read at one moment.
public struct EstimateBooks: Sendable {
    /// The accounts that the person sees, in the panel's order, and those that he hid.
    var accounts: [Account], hidden: [Account]
    var readings: [[SentReading]], askings: [Asking]
    /// Of the thirty days before now.
    var record: WorkRecord, runs: [Run]
    /// The estimates with their loop, oldest first.
    var open: [EstimateRow]
    /// The latest that the next ones learn from.
    var taught: [EstimateRow]
    /// The estimate that the request names: nil when none of that number is kept, and else as it reads, which is nil again for a row of a later version.
    var named: EstimateRow??

    /// How many estimates are learned from.
    public static let mostTaught = PastMisses.most

    public init(
        accounts: [Account], hidden: [Account], readings: [[SentReading]], askings: [Asking], record: WorkRecord, runs: [Run], open: [EstimateRow], taught: [EstimateRow], named: EstimateRow??
    ) {
        (self.accounts, self.hidden, self.readings, self.askings) = (accounts, hidden, readings, askings)
        (self.record, self.runs, self.open, self.taught, self.named) = (record, runs, open, taught, named)
    }
}

/// One request for an estimate, answered from the record: the text, and what the record is to keep of it. It reads nothing and writes nothing. Whoever holds the
/// record reads the books, writes what this says, and asks for the answer with the numbers that the writing gave.
///
/// Every open estimate is worked out from the runs first, so what its work took is on record however the request goes on, and what the next estimates learn is what is
/// known now. A word that a work is over is taken before that, so one that comes when the row is about to be settled still counts.
public struct EstimateDesk: Sendable {
    /// The word on the estimate of a number that the asker said: when its work was over, or nil that it is not.
    public private(set) var word: (number: Int, overAt: Date?)?
    /// The open rows that came out otherwise than they were kept.
    public private(set) var rows: [EstimateRow] = []
    /// The estimates to keep, oldest first, all of them of the asker's loop.
    public private(set) var new: [KeptEstimate] = []

    private let ask: EstimateAsk, asker: AskingLoop?, books: EstimateBooks, words: TimeWords
    private var said = EstimateAnswer.said("")
    /// Whether the answer is an estimate that has a number once it is kept.
    private var isForKeeping = false

    public init(_ ask: EstimateAsk, from asker: AskingLoop?, _ books: EstimateBooks, _ words: TimeWords) {
        (self.ask, self.asker, self.books, self.words) = (ask, asker, books, words)
        do {
            switch ask.question {
            case .price(let layout, let first, let files, let isMeasured): try price(layout, beside: first, files, isMeasured: isMeasured)
            case .headCount(let launch): estimate(Takeoff(launch), NamedFiles([:]), ended: workOut(books.open).ended)
            case .again(let number, let isOver, let layout): try again(number, isOver: isOver, layout)
            }
        } catch {
            said = .refused(error.description)
        }
    }

    public var hasNothingToWrite: Bool { word == nil && rows.isEmpty && new.isEmpty }

    /// The answer, with its last line on the numbers.
    ///
    /// - `numbers`: those that `new` was given, in its order. Nil when nothing could be written.
    public func answer(_ numbers: [Int]?) -> EstimateAnswer {
        guard case .said(let text) = said else { return said }
        let last: String? = if isForKeeping {
            asker == nil ? "No session is known to have asked for this, so it is not kept and has no number." : numbers.map(numbered) ?? "It could not be kept, so it has no number."
        } else if let word, numbers == nil {
            word.overAt == nil ? "That its work is not over after all could not be kept." : "That its work is over could not be kept."
        } else {
            nil
        }
        return .said([text, last].compactMap(\.self).joined(separator: "\n"))
    }

    private func numbered(_ numbers: [Int]) -> String {
        let over = "When the work is over, say so with the number: it then says what the work took, and the next estimates learn from it."
        guard case .price(_, let first?, _, _) = ask.question else { return "This is estimate \(numbers[0]). Asked for by that number, it says how its work goes. \(over)" }
        return "The first is estimate \(first.number ?? numbers[0]), and as changed it is estimate \(numbers.last!). Asked for by its number, each says how its work goes. \(over)"
    }

    // MARK: - An estimate

    private mutating func price(_ layout: Takeoff, beside first: EstimateAsk.First?, _ files: NamedFiles, isMeasured: Bool) throws(Takeoff.Refusal) {
        if let first, let number = first.number, !(try named(number).said.isOf(first.layout)) {
            throw Takeoff.Refusal("Estimate \(number) was not made from the layout in beside. Beside a number stands the layout that its estimate was made from.")
        }
        if isMeasured, let yardsticks = Yardsticks(of: layout, beside: first?.layout, files: files, session: asker?.session, runs: books.runs, record: books.record, at: words.now) {
            said = .said(YardstickText.text(yardsticks))
            return
        }
        let ended = workOut(books.open).ended
        isForKeeping = true
        guard let first else {
            keep([estimate(layout, files, ended: ended)])
            return
        }
        do {
            let both = try Comparison(of: first.layout, beside: layout, files: files, session: asker?.session, runs: books.runs, record: books.record, ended: ended, at: words.now)
            said = .said(ComparisonText.text(both, on: accounts))
            keep((first.number == nil ? [both.first] : []) + [both.changed])
        } catch {
            // Only one of the two says sizes, so nothing is priced and nothing is kept.
            (said, isForKeeping) = (.said("\(error)"), false)
        }
    }

    @discardableResult
    private mutating func estimate(_ layout: Takeoff, _ files: NamedFiles, ended: [EndedEstimate]) -> Estimate {
        let estimate = Estimate(of: layout, files: files, session: asker?.session, runs: books.runs, record: books.record, ended: ended, at: words.now)
        said = .said(EstimateText.text(estimate, on: accounts))
        return estimate
    }

    private mutating func keep(_ estimates: [Estimate]) {
        if let asker { new = estimates.map { KeptEstimate($0, by: asker.loop, runs: books.runs) } }
    }

    // MARK: - A kept one, asked for again

    private mutating func again(_ number: Int, isOver: Bool?, _ layout: Takeoff?) throws(Takeoff.Refusal) {
        var row = try named(number), open = books.open
        // The word is the asking loop's alone. The first one stands, because saying it again is also how the account is asked for.
        if let isOver, let loop = row.loop, loop == asker?.loop, isOver == (row.overAt == nil) {
            row.overAt = isOver ? words.now : nil
            word = (number, row.overAt)
        }
        open = open.map { $0.number == number ? row : $0 }
        let worked = workOut(open)
        if let one = worked.rows.first(where: { $0.row.number == number }), !one.row.isSettled, let work = one.work {
            var again = AskedAgain(work, among: worked.pieces)
            again.isAccountAsked = isOver ?? false
            again.later = open.filter { $0.loop == row.loop && $0.number > number }.map { ($0.number, $0.said.at) }
            said = .said(EstimateReadingText.text(again, layout: layout, on: accounts) { Estimator(NamedFiles([:]), nil, books.runs, books.record, worked.ended, at: words.now).learned })
        } else {
            let settled = worked.rows.first { $0.row.number == number }?.row ?? row
            said = .said(EstimateReadingText.text(settled, layout: layout, on: accounts))
        }
    }

    private func named(_ number: Int) throws(Takeoff.Refusal) -> EstimateRow {
        guard let named = books.named else { throw Takeoff.Refusal("No estimate \(number) is kept. One that nobody acted on goes after thirty days.") }
        guard let row = named else { throw Takeoff.Refusal("Estimate \(number) was kept by a later version of QotaFolio, and this one cannot read it.") }
        return row
    }

    // MARK: - What every request works out

    /// The open rows as the runs now have them, those of them to write, and the estimates that the next one learns from.
    private mutating func workOut(_ open: [EstimateRow]) -> (rows: [(row: EstimateRow, work: EstimateWork?)], pieces: WorkPieces, ended: [EndedEstimate]) {
        let pieces = WorkPieces(books.runs, books.record.runs, at: words.now)
        var worked: [(row: EstimateRow, work: EstimateWork?)] = []
        for before in open {
            var row = before
            let work = row.work(outFrom: pieces)
            worked.append((row, work))
            if row != before { rows.append(row) }
        }
        let numbers = Set(open.map(\.number))
        return (worked, pieces, books.taught.filter { !numbers.contains($0.number) }.compactMap(\.ended) + worked.compactMap(\.row.ended))
    }

    private var accounts: EstimateAccounts {
        EstimateAccounts(books.accounts, hidden: books.hidden, readings: books.readings, askings: books.askings, record: books.record, words: words, sessionWeek: asker?.week)
    }
}
