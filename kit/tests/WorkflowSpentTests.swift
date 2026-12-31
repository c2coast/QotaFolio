import Foundation
import Kit
import Testing

/// What a workflow's agents spent. Claude Code lists no agent of a workflow, so no row of a post names one, and only its
/// turns in `work` say what it did. Every token is priced by hand at Opus 5.6's list price: a million tokens written to
/// the cache for an hour cost $8 and a million of output $20, so 100,000 written and 10,000 of output cost
/// $0.80 + $0.20 = $1.00.
@Suite("What a workflow's agents spent")
struct WorkflowSpentTests {
    typealias Rows = RoomSpentTests
    static let fable = "claude-fable-5-2", opus = "claude-opus-5-6"

    /// A turn of a workflow's agent, as the mod says it, that began at `started`.
    static func turn(_ id: String, _ model: String = opus, conversation: String = "c1", started: Int = 10, written1h: Int, output: Int) -> String {
        #"""
        {"turn": "\#(id)", "agent": "w-\#(id)", "conversation": "\#(conversation)", "parent": "main", "kind": "workflow", "workflow": "wf1",
         "type": "general-purpose", "background": true, "opened": "launch", "whole": true, "model": "\#(model)", "effort": "high",
         "startedAt": \#(Rows.at(started)), "endedAt": \#(Rows.at(started + 5)), "requests": 1, "first": \#(written1h), "last": \#(written1h),
         "input": 0, "written5m": 0, "written1h": \#(written1h), "read": 0, "output": \#(output)}
        """#
    }

    /// The conversation rises by $2.00, of which the workflow's agent spent $1.00.
    @Test("A workflow's agent on Opus under a Fable main loop is booked to Opus")
    func itsOwnModel() {
        var seat = Rows.Seat(pid: 100, session: "s")
        _ = seat.post(1, "c1", 1.0, main: Self.fable)
        let taken = seat.post(30, "c1", 3.0, main: Self.fable, work: [Self.turn("t1", written1h: 100_000, output: 10_000)])
        #expect(Rows.spent(taken, [Self.fable: 1.0, Self.opus: 1.0]))
    }

    /// The app starts in the middle of a workflow. Its seat's memory begins at 0:20 with the conversation at $5.00, and the
    /// turn, which began at 0:10 and is first said at 0:30, has already cost $1.00: that is in no rise the seat has seen, so
    /// the $0.50 of the post is the main loop's. By 0:40 it wrote 10,000 tokens more, which is $0.20 of the $0.30.
    @Test("A workflow's agent that began before the seat's memory did starts from what it first says")
    func beforeTheStart() {
        var seat = Rows.Seat(pid: 100, session: "s")
        _ = seat.post(20, "c1", 5.0, main: Self.fable)
        #expect(Rows.spent(seat.post(30, "c1", 5.5, main: Self.fable, work: [Self.turn("t1", written1h: 100_000, output: 10_000)]), [Self.fable: 0.5]))
        #expect(Rows.spent(seat.post(40, "c1", 5.8, main: Self.fable, work: [Self.turn("t1", written1h: 100_000, output: 20_000)]), [Self.fable: 0.1, Self.opus: 0.2]))
    }

    /// Of four turns, t1 is said at $1.00 and then at $0.20, as by a copy of the mod that was loaded again, so its second post
    /// spends nothing. t2 is on a model that no price is known for. t3 is of the conversation before a `/clear`. t4 is on Haiku
    /// 5.5, named with a date: 1,000,000 of output is $0.50. The posts rise by $1.00, by $0.25 and by $1.50.
    @Test("A total that fell counts nothing, and a model with no list price and another conversation's turn stay with the main loop")
    func staysWithTheMainLoop() {
        var seat = Rows.Seat(pid: 100, session: "s")
        let haiku = "claude-haiku-5-5-20261015"
        _ = seat.post(1, "c1", 1.0, main: Self.fable)
        #expect(Rows.spent(seat.post(30, "c1", 2.0, main: Self.fable, work: [Self.turn("t1", written1h: 100_000, output: 10_000)]), [Self.opus: 1.0]))
        #expect(Rows.spent(seat.post(40, "c1", 2.25, main: Self.fable, work: [Self.turn("t1", written1h: 0, output: 10_000)]), [Self.fable: 0.25]))
        let last = seat.post(50, "c1", 3.75, main: Self.fable, work: [
            Self.turn("t2", "claude-opus-7", written1h: 100_000, output: 10_000),
            Self.turn("t3", conversation: "c0", written1h: 100_000, output: 10_000),
            Self.turn("t4", haiku, written1h: 0, output: 1_000_000),
        ])
        #expect(Rows.spent(last, [Self.fable: 1.0, haiku: 0.5]))
    }
}
