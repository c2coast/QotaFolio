import Foundation
@testable import Hub
import Kit
import Testing

/// `GET /v1/health`: the hub carries the text its host writes, and hands the host the week of each session in the Room.
@Suite("The hub's health route")
struct HubHealthTests {
    /// The weeks the host was handed at each ask.
    final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var weeks: [[SessionWeek]] = []
        func add(_ asked: [SessionWeek]) { lock.withLock { weeks.append(asked) } }
        var all: [[SessionWeek]] { lock.withLock { weeks } }
    }

    @Test("The host's text is the answer, and the host is handed the week of the session that posted, which the hub's weeks say too")
    func textAndWeeks() async throws {
        let asked = Asked()
        try await withHub(at: HubTests.now, health: { weeks in asked.add(weeks); return "the list\n" }) { hub, socket in
            #expect(Hub.askHealth(socket) == .answer(status: 200, text: "the list\n"))
            #expect(await hub.weeks == [])
            let poster = Caller(socket)
            poster.send(Caller.post(HubTests.limits(#"[{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00Z"}]"#)))
            #expect(poster.answers(1).count == 1)
            #expect(Hub.askHealth(socket) == .answer(status: 200, text: "the list\n"))
            #expect(await hub.weeks == [.resets(HubTests.week)])
        }
        #expect(asked.all == [[], [.resets(HubTests.week)]])
    }

    /// Closed by the test: what the host's closure awaits.
    final class Gate: @unchecked Sendable {
        private let made = AsyncStream.makeStream(of: Void.self)
        func open() { made.continuation.finish() }
        func wait() async { for await _ in made.stream {} }
    }

    @Test("The hub's queue never waits for the host: a stop while the list is awaited returns at once, and the late text is written to no one")
    func stopWhileAwaited() async throws {
        let asked = Asked()
        let gate = Gate()
        try await withHub(at: HubTests.now, health: { weeks in asked.add(weeks); await gate.wait(); return "late\n" }) { hub, socket in
            let caller = Caller(socket)
            caller.send("GET /v1/health HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            #expect(try await within(.seconds(2)) { !asked.all.isEmpty })
            await hub.stop()
            gate.open()
            #expect(caller.answers(1) == [.notRunning])
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test("A connection's answers keep their order: a room asked after the list is held until the list is written")
    func order() async throws {
        try await withHub(at: HubTests.now, health: { _ in try? await Task.sleep(for: .milliseconds(150)); return "the list\n" }) { _, socket in
            let caller = Caller(socket)
            caller.send("GET /v1/health HTTP/1.1\r\nhost: qotafolio\r\n\r\nGET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            #expect(caller.answers(2) == [.answer(status: 200, text: "the list\n"), .answer(status: 200, text: HubTests.empty)])
        }
    }

    @Test("A list that comes after its caller left is written to no one, though the next caller holds the same descriptor")
    func callerLeft() async throws {
        let asked = Asked()
        let gate = Gate()
        try await withHub(at: HubTests.now, health: { weeks in asked.add(weeks); await gate.wait(); return "late\n" }) { _, socket in
            do {
                let leaving = Caller(socket)
                leaving.send("GET /v1/health HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
                #expect(try await within(.seconds(2)) { !asked.all.isEmpty })
            }
            // The hub reads the close and drops the connection, so the system may give its descriptor to the next.
            try await Task.sleep(for: .milliseconds(50))
            let next = Caller(socket)
            next.send("GET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            #expect(next.answers(1) == [.answer(status: 200, text: HubTests.empty)])
            gate.open()
            try await Task.sleep(for: .milliseconds(50))
            next.send("GET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n")
            #expect(next.answers(1) == [.answer(status: 200, text: HubTests.empty)])
        }
    }

    @Test("A hub with no host for it answers 404, as to a question it does not know")
    func noHost() async throws {
        try await withHub(at: HubTests.now) { _, socket in
            #expect(Hub.askHealth(socket) == .answer(status: 404, text: "QotaFolio has no question GET /v1/health.\n"))
        }
    }

    @Test("Health is a GET in version 1, and nothing else is the question")
    func question() {
        #expect(Question(Request(method: "GET", target: "/v1/health", body: Data())) == .health)
        #expect(Question(Request(method: "POST", target: "/v1/health", body: Data())) == .unknown)
        #expect(Question(Request(method: "GET", target: "/v2/health", body: Data())) == .unknown)
    }
}
