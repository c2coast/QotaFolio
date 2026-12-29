import Foundation
import Kit
@testable import QotaFolioKit
import Testing

/// One account's pace played through a script, as the account's loop plays it in the app: when the pace says an
/// asking is due, the asking begins at once, its answer comes `takes` later, and each event of the script lands at
/// its second. Nothing here decides when to ask. Every time comes from the pace, so a test reads the askings the
/// pace makes. Times are whole seconds from the rehearsal's zero, and the wall reads `Polls.moment` at zero.
struct Rehearsal {
    struct Asked: Equatable, CustomTestStringConvertible {
        /// Seconds from the rehearsal's zero.
        let at: Double
        let trigger: PollTrigger
        var testDescription: String { "\(trigger) at \(at) s" }
    }

    var pace: AccountPace
    var world = World()
    /// How long each answer takes.
    var takes: Duration = .zero
    /// What an asking that began at this instant comes to: a reading unless the test says otherwise.
    var answer: (PollInstant) -> Answer = { _ in .reading(resets: []) }
    private(set) var now: PollInstant
    private(set) var askings: [Asked] = []
    /// When the account is next due, as the pace last said; nil while an asking is in the air.
    private(set) var due: Due?
    private var flight: (ends: PollInstant, answer: Answer)?

    init(pace: AccountPace, at second: Int = 0, takes: Duration = .zero) {
        (self.pace, self.now, self.takes) = (pace, Self.instant(second), takes)
        decide()
    }

    static func instant(_ second: Int) -> PollInstant {
        PollInstant(rawValue: .seconds(second))
    }

    var isAsking: Bool { flight != nil }

    /// Plays the pace up to `second`: every answer and every asking that falls due by then, in time order, an answer
    /// before an asking at the same second.
    mutating func run(to second: Int) {
        let end = Self.instant(second)
        while askings.count < 100_000 {
            let asks = flight == nil ? due.map { max($0.at, now) } : nil
            guard let next = [flight?.ends, asks].compactMap({ $0 }).min(), next <= end else { break }
            now = next
            if let flight, flight.ends == next {
                self.flight = nil
                pace.settled(flight.answer, at: now)
                decide()
            } else if let due {
                pace.asked(due, at: now)
                askings.append(Asked(at: now.rawValue.timeIntervalValue, trigger: due.trigger))
                self.due = nil
                flight = (now.adding(takes), answer(now))
            }
        }
        now = end
    }

    /// A session reports work on the account. The loop decides again only when the mark is new.
    mutating func mark() {
        if pace.mark(at: now) { decide() }
    }

    /// Somebody asks for the account now.
    mutating func attend(_ trigger: PollTrigger) {
        pace.pending = trigger
        decide()
    }

    /// The world every account shares changes.
    mutating func change(_ change: (inout World) -> Void) {
        change(&world)
        decide()
    }

    /// The loop decides when it waits, and not while an asking is in the air: the asking's end decides next.
    private mutating func decide() {
        guard flight == nil else { return }
        due = pace.next(in: world, at: now, wall: Polls.moment + now.rawValue.timeIntervalValue)
    }
}
