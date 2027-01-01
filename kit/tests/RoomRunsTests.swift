import Foundation
import Kit
import Testing

/// The runs that a post's `work` becomes, by the rule at the head of `RoomRuns.swift`. Every post and every run is written
/// by hand.
@Suite("The runs a post says")
struct RoomRunsTests {
    typealias Rows = RoomSpentTests
    typealias Turn = HandTurn

    /// A person's prompt at 0:00 opens m1, whose main loop launches a1 at 0:10 and a2 at 0:12. Both report by 0:40. At 1:00
    /// the main loop writes to a1 again, which is a turn of its own, t3, and m1 ends at 1:30. m1 and t3 each say the length of
    /// a brief, and neither is an agent's launch.
    @Test("Three posts of two agents, one written to again, and a turn of the main loop are the runs written out here")
    func sequence() {
        var seat = Rows.Seat(pid: 100, session: "s")
        let first = seat.post(20, "c1", 0, work: [
            Turn.said("m1", "main", "main", opened: "person", parent: nil, from: 0, to: 12, requests: 1, context: (20_000, 20_000), tokens: [5, 0, 20_000, 0, 300],
                      #", "briefChars": 6"#),
            Turn.said("t1", "a1", "subagent", opened: "launch", from: 10, to: 18, requests: 1, context: (9_000, 9_000), tokens: [3, 9_000, 0, 0, 40],
                      #", "type": "Explore", "briefChars": 16"#),
            Turn.said("t2", "a2", "subagent", opened: "launch", from: 12, to: 19, requests: 2, context: (8_000, 8_500), tokens: [4, 8_500, 0, 8_000, 90],
                      #", "briefChars": 8"#),
        ])
        let second = seat.post(45, "c1", 0, work: [
            Turn.said("t1", "a1", "subagent", opened: "launch", from: 10, to: 30, outcome: "answer", requests: 3, context: (9_000, 12_000), tokens: [9, 12_000, 0, 20_000, 400],
                      #", "type": "Explore", "answerChars": 1200, "briefChars": 16"#),
            Turn.said("t2", "a2", "subagent", opened: "launch", from: 12, to: 40, outcome: "error", requests: 2, context: (8_000, 8_500), tokens: [4, 8_500, 0, 8_000, 90],
                      #", "briefChars": 8"#),
        ])
        let third = seat.post(95, "c1", 0, work: [
            Turn.said("m1", "main", "main", opened: "person", parent: nil, from: 0, to: 90, outcome: "answer", requests: 4, context: (20_000, 23_000), tokens: [20, 0, 23_000, 64_000, 900]),
            Turn.said("t3", "a1", "subagent", opened: "message", from: 60, to: 80, outcome: "answer", requests: 1, context: (12_500, 12_500), tokens: [2, 500, 0, 12_000, 70],
                      #", "type": "Explore", "answerChars": 90, "briefChars": 6"#),
        ])
        #expect(first.spent?.runs == [
            Turn.run("m1", "c1", .main, opened: .person, parent: nil, from: 0, to: 12, requests: 1, context: (20_000, 20_000), tokens: [5, 0, 20_000, 0, 300]),
            Turn.run("t1", "a1", .subagent, opened: .launch, type: "Explore", from: 10, to: 18, requests: 1, context: (9_000, 9_000), tokens: [3, 9_000, 0, 0, 40], briefChars: 16),
            Turn.run("t2", "a2", .subagent, opened: .launch, from: 12, to: 19, requests: 2, context: (8_000, 8_500), tokens: [4, 8_500, 0, 8_000, 90], briefChars: 8),
        ])
        #expect(second.spent?.runs == [
            Turn.run("t1", "a1", .subagent, opened: .launch, type: "Explore", from: 10, to: 30, outcome: .answer, requests: 3, context: (9_000, 12_000), tokens: [9, 12_000, 0, 20_000, 400], answerChars: 1200, briefChars: 16),
            Turn.run("t2", "a2", .subagent, opened: .launch, from: 12, to: 40, outcome: .error, requests: 2, context: (8_000, 8_500), tokens: [4, 8_500, 0, 8_000, 90], briefChars: 8),
        ])
        #expect(third.spent?.runs == [
            Turn.run("m1", "c1", .main, opened: .person, parent: nil, from: 0, to: 90, outcome: .answer, requests: 4, context: (20_000, 23_000), tokens: [20, 0, 23_000, 64_000, 900]),
            Turn.run("t3", "a1", .subagent, opened: .message, type: "Explore", from: 60, to: 80, outcome: .answer, requests: 1, context: (12_500, 12_500), tokens: [2, 500, 0, 12_000, 70], answerChars: 90),
        ])
        #expect([first, second, third].allSatisfy { $0.work && !$0.older })
    }

    /// The pane posts before its lead does, and again after the lead's row names it, of type `reviewer` and launched by the
    /// lead's main loop, in the conversation c9. The pane's own agent is launched by the pane's main loop, c1.
    @Test("A pane's main loop is of kind pane, keeps the length of its launch's brief, and takes its type and its parent from its lead's row")
    func pane() {
        let launch = Turn.said("p1", "main", "main", opened: "launch", parent: nil, from: 5, to: 9, requests: 1, context: (7_000, 7_000), tokens: [1, 0, 7_000, 0, 10],
                               #", "briefChars": 6"#)
        let own = Turn.said("t1", "a1", "subagent", opened: "launch", from: 6, to: 9, requests: 1, context: (7_000, 7_000), tokens: [1, 0, 7_000, 0, 10])
        let typed = Turn.said("p2", "main", "main", opened: "person", parent: nil, from: 20, to: 21, requests: 1, context: (7_000, 7_000), tokens: [1, 0, 7_000, 0, 10],
                              #", "briefChars": 6"#)
        func paned(_ turn: String, _ opened: Run.Opened, parent: String?, type: String?, from: Int, to: Int, briefChars: Int? = nil) -> Run {
            Turn.run(turn, "c1", .pane, opened: opened, parent: parent, type: type, from: from, to: to, requests: 1, context: (7_000, 7_000), tokens: [1, 0, 7_000, 0, 10],
                     briefChars: briefChars)
        }
        var seat = Rows.Seat(pid: 200, session: "pane", teammate: "worker@team")
        #expect(seat.post(10, "c1", 0, work: [launch, own]).spent?.runs == [
            paned("p1", .launch, parent: nil, type: nil, from: 5, to: 9, briefChars: 6),
            Turn.run("t1", "a1", .subagent, opened: .launch, from: 6, to: 9, requests: 1, context: (7_000, 7_000), tokens: [1, 0, 7_000, 0, 10]),
        ])
        seat.become(100, "lead", teammate: nil)
        _ = seat.post(11, "c9", 0, #"{"id": "worker@team", "kind": "pane", "parent": "main", "type": "reviewer", "status": "running", "startedAt": \#(Hand.at(4))}"#)
        seat.become(200, "pane", teammate: "worker@team")
        #expect(seat.post(30, "c1", 0, work: [launch, typed]).spent?.runs == [
            paned("p1", .launch, parent: "c9", type: "reviewer", from: 5, to: 9, briefChars: 6),
            paned("p2", .person, parent: "c9", type: "reviewer", from: 20, to: 21),
        ])
        // The lead clears its conversation, and the pane is still of the one that launched it.
        seat.become(100, "lead", teammate: nil)
        _ = seat.post(40, "c10", 0, #"{"id": "worker@team", "kind": "pane", "parent": "main", "type": "reviewer", "status": "running", "startedAt": \#(Hand.at(4))}"#)
        seat.become(200, "pane", teammate: "worker@team")
        #expect(seat.post(50, "c1", 0, work: [launch]).spent?.runs.map(\.parent) == ["c9"])
    }

    /// Posted at 0:30. A local model's turn, a turn whose requests are below zero, one with an id of 201 units and one that is
    /// no object leave nothing. The last says it started at 0:50 and ended at 1:00. Its turn read 1,200 million tokens, which
    /// is 1,200 requests on a context of a million, and its kind and its outcome are words this build does not know.
    @Test("An entry that does not read and a model of nobody's plan leave no run, and a time later than the post is the post's")
    func leniently() {
        var seat = Rows.Seat(pid: 100, session: "s")
        func turn(_ id: String, model: String = "claude-opus-5-6", requests: Int = 1) -> String {
            Turn.said(id, "a1", "subagent", opened: "message", model: model, from: 1, to: 2, requests: requests, context: (1, 1), tokens: [1, 1, 1, 1, 1])
        }
        let last = Turn.said("t9", "a9", "dreamer", opened: "message", from: 50, to: 60, outcome: "vanished", requests: 1_200, context: (1_000_000, 1_000_000),
                             tokens: [0, 0, 1_000_000, 1_200_000_000, 5])
        let taken = seat.post(30, "c1", 0, work: [turn("t1", model: "qwen-3"), turn("t2", requests: -1), turn(String(repeating: "t", count: 201)), "7", last])
        #expect(taken.work)
        #expect(taken.spent?.runs == [
            Turn.run("t9", "a9", .unknown, opened: .message, from: 30, to: 30, outcome: .unknown, requests: 1_200, context: (1_000_000, 1_000_000),
                     tokens: [0, 0, 1_000_000, 1_200_000_000, 5]),
        ])
    }

    /// The plugin and the app are updated at different moments. The first entry is from a later plugin, with a field and a kind of value that this
    /// app does not know, and the second from one before the three numbers.
    @Test("The steps, the first read and the last output of a turn reach its run, beside a field the app does not know and beside an entry without them")
    func stepsOfATurn() {
        var seat = Rows.Seat(pid: 100, session: "s")
        let taken = seat.post(30, "c1", 0, work: [
            Turn.said("t1", "a1", "subagent", opened: "launch", from: 5, to: 15, requests: 2, context: (9_000, 12_000), tokens: [9, 12_000, 0, 9_700, 400],
                      #", "steps": 4, "firstRead": 700, "lastOutput": 240, "ofALaterPlugin": {"a": [1]}"#),
            Turn.said("t2", "a2", "subagent", opened: "launch", from: 5, to: 15, requests: 1, context: (10, 10), tokens: [1, 2, 3, 4, 5]),
        ])
        #expect(taken.work)
        #expect(taken.spent?.runs == [
            Turn.run("t1", "a1", .subagent, opened: .launch, from: 5, to: 15, requests: 2, context: (9_000, 12_000), tokens: [9, 12_000, 0, 9_700, 400],
                     steps: 4, firstRead: 700, lastOutput: 240),
            Turn.run("t2", "a2", .subagent, opened: .launch, from: 5, to: 15, requests: 1, context: (10, 10), tokens: [1, 2, 3, 4, 5]),
        ])
    }

    /// The copy loaded at 2 has the seat. The one loaded at 1 heard t1 begin, and posts once more, naming no agent.
    @Test("A post from an older copy of the mod changes nothing in the Room, and its work is kept")
    func olderCopy() {
        var seat = Rows.Seat(pid: 100, session: "s")
        _ = seat.post(10, "c1", 0.5, loaded: 2, Rows.agent("a1", Rows.opus, 0.1))
        let before = seat.room.text(for: [100], agent: nil, width: nil, at: Rows.at(20), zone: RoomContractTests.utc)
        let older = seat.post(20, "c1", 0.75, loaded: 1, work: [
            Turn.said("t1", "a1", "subagent", opened: "launch", from: 5, to: 15, requests: 2, context: (10, 20), tokens: [1, 2, 3, 4, 5]),
        ])
        #expect(older == Taken(older: true, work: true, spent: Spent(at: Rows.date(20), week: Rows.week, dollars: [:], finished: [], runs: [
            Turn.run("t1", "a1", .subagent, opened: .launch, from: 5, to: 15, requests: 2, context: (10, 20), tokens: [1, 2, 3, 4, 5]),
        ])))
        #expect(seat.room.text(for: [100], agent: nil, width: nil, at: Rows.at(20), zone: RoomContractTests.utc) == before)
        #expect(before.contains("1 agent"))
    }
}
