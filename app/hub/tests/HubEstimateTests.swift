import Darwin
import Foundation
@testable import Hub
import Kit
import Testing

/// `POST /v1/estimate`: the hub reads the request with Kit, says who asks as the Room knows him, and carries the answer with its status. This test's own process
/// is the caller, so the seat it posts from is its own.
@Suite("The hub's estimate route")
struct HubEstimateTests {
    struct Asked: Sendable { let number: Int?, asker: AskingLoop? }

    static func ask(_ socket: URL, _ body: String) -> Heard? {
        let caller = Caller(socket)
        caller.send(Caller.post(body, to: "/v1/estimate"))
        return caller.answers(1).first
    }

    static let session = #"{"session": {"id": "s1", "conversation": "c1", "limits": [{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00Z"}]}, "agents": ["#
        + #"{"id": "main", "kind": "main", "model": "claude-opus-5-6", "effort": "high", "context": {"tokens": 200000}, "status": "running", "startedAt": \#(HubTests.now)},"#
        + #"{"id": "a1", "kind": "subagent", "model": "claude-sonnet-5-6", "effort": "low", "context": {"tokens": 9000}, "status": "running", "startedAt": \#(HubTests.now)}]}"#

    /// First nobody has posted, then this process has.
    @Test("The host hears who asks: nobody, the session's main loop, and an agent of it by its id")
    func whoAsks() async throws {
        let asked = Told<Asked>()
        try await withHub(at: HubTests.now, estimate: { asked.add(Asked(number: $0.number, asker: $1)); return .said("the text") }) { _, socket in
            #expect(Self.ask(socket, #"{"number": 1}"#) == .answer(status: 200, text: "the text"))
            let poster = Caller(socket)
            poster.send(Caller.post(Self.session))
            #expect(poster.answers(1).count == 1)
            #expect(Self.ask(socket, #"{"number": 2}"#) == .answer(status: 200, text: "the text"))
            #expect(Self.ask(socket, #"{"number": 3, "agent": "a1"}"#) == .answer(status: 200, text: "the text"))
            let stranger = Self.ask(socket, #"{"number": 4, "agent": "a9"}"#)
            #expect(stranger == .answer(status: 400, text: AskingLoop.Unknown(agent: "a9").description))
        }
        let week = SessionWeek.resets(HubTests.week)
        #expect(asked.all.map(\.number) == [1, 2, 3])
        #expect(asked.all.map(\.asker) == [
            nil, AskingLoop(loop: "c1", session: CallingSession(model: "claude-opus-5-6", effort: .high, context: 200_000), week: week),
            AskingLoop(loop: "a1", session: CallingSession(model: "claude-sonnet-5-6", effort: .low, context: 9_000), week: week),
        ])
    }

    /// An unknown number is the host's to refuse, and 404 stays what a hub says that does not know the route.
    @Test("What the host refuses is 400, what it cannot do is 500, and a hub with no host for it answers 404", arguments: [
        (EstimateAnswer.refused("No estimate 12 is kept."), 400), (.noRecord, 500), (.said("said"), 200),
    ])
    func statuses(answer: EstimateAnswer, status: Int) async throws {
        try await withHub(at: HubTests.now, estimate: { _, _ in answer }) { _, socket in
            guard case .answer(status, let text)? = Self.ask(socket, #"{"number": 12}"#) else { Issue.record("not \(status)"); return }
            #expect(["No estimate 12 is kept.", "QotaFolio's record did not open, so nothing can be estimated.", "said"].contains(text))
        }
        try await withHub(at: HubTests.now) { _, socket in
            #expect(Self.ask(socket, #"{"number": 12}"#) == .answer(status: 404, text: "QotaFolio has no question POST /v1/estimate.\n"))
        }
    }

    @Test("A body that does not read is refused with 400 before the host is asked")
    func refused() async throws {
        let asked = Told<Asked>()
        try await withHub(at: HubTests.now, estimate: { asked.add(Asked(number: $0.number, asker: $1)); return .said("") }) { _, socket in
            for (body, why) in [("", "The request is not a JSON object."), (#"{"over": true}"#, "The request asks for nothing."), (#"{"layout": {}}"#, "The layout: name is missing.")] {
                guard case .answer(400, let text)? = Self.ask(socket, body) else { Issue.record("\(body) is not refused"); continue }
                #expect(text.hasPrefix(why))
            }
        }
        #expect(asked.all.isEmpty)
    }

    /// Some 300 levels were once more than the stack of the hub's queue holds, and a request of under a kilobyte ended the whole app. The last request shows that the hub still stands.
    @Test("A request nested 500 deep is refused with 400, and the hub answers the next one", arguments: [("[", "]"), (#"{"a":"#, "}")])
    func deep(opens: String, closes: String) async throws {
        try await withHub(at: HubTests.now, estimate: { _, _ in .said("the next") }) { _, socket in
            let nested = String(repeating: opens, count: 500) + "1" + String(repeating: closes, count: 500)
            guard case .answer(400, let text)? = Self.ask(socket, #"{"layout": \#(nested)}"#) else { Issue.record("not refused"); return }
            #expect(text.hasPrefix("The request is not a JSON object."))
            #expect(Self.ask(socket, #"{"number": 1}"#) == .answer(status: 200, text: "the next"))
        }
    }

    /// The host is slow, and the hub answers another caller meanwhile. On one connection the answers keep their order.
    @Test("The hub answers others while an estimate is worked out")
    func awaited() async throws {
        let gate = HubHealthTests.Gate(), asked = Told<Asked>()
        try await withHub(at: HubTests.now, estimate: { asked.add(Asked(number: $0.number, asker: $1)); await gate.wait(); return .said("late") }) { _, socket in
            let caller = Caller(socket)
            caller.send(Caller.post(#"{"number": 1}"#, to: "/v1/estimate") + "GET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            let isAsked = try await within { asked.all.count == 1 }
            #expect(isAsked)
            #expect(Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty))
            gate.open()
            #expect(caller.answers(2) == [.answer(status: 200, text: "late"), .answer(status: 200, text: HubTests.empty)])
        }
    }
}
