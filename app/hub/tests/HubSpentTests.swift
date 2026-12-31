import Foundation
@testable import Hub
import Kit
@testable import QotaFolioKit
import Testing

/// What a post spent, through the hub's real socket, at 14:32:05 UTC on 10 December 2026. The dollars are halves and
/// quarters, which a double holds exactly: the conversation rises from $0.5 to $0.75, and a1, on Sonnet, from $0.125 to
/// $0.25 and ends, so a1's part is $0.125 and the main loop's, on Opus, $0.25 − $0.125 = $0.125.
@Suite("What a post spent, through the hub")
struct HubSpentTests {
    static let now = HubTests.now

    /// A post of session s1 from the copy of the mod loaded at `loaded`, whose week resets at 10:00 UTC on 13 December.
    static func post(loaded: Int, cost: Double, a1 cost1: Double, ended: Bool) -> String {
        let a1 = #"{"id": "a1", "kind": "subagent", "parent": "main", "model": "claude-sonnet-5-5", "effort": "medium", "status": "\#(ended ? "finished" : "running")", "startedAt": \#(now - 30_000)"#
            + (ended ? #", "endedAt": \#(now - 1_000)"# : "") + #", "cost": \#(cost1)}"#
        return #"""
            {"session": {"id": "s1", "loaded": \#(loaded), "conversation": "c1", "cost": \#(cost),
                         "limits": [{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00.000Z"}]},
             "agents": [{"id": "main", "kind": "main", "model": "claude-opus-5-5", "status": "running", "startedAt": \#(now - 60_000)}, \#(a1)]}
            """#
    }

    /// The same post with one turn of a1 in `work`, with these requests answered.
    static func work(loaded: Int, requests: Int) -> String {
        post(loaded: loaded, cost: 0.5, a1: 0.125, ended: false).trimmingCharacters(in: .whitespacesAndNewlines).dropLast() + #"""
            , "work": [{"turn": "t1", "agent": "a1", "conversation": "c1", "parent": "main", "kind": "subagent", "opened": "launch", "whole": true,
                        "model": "claude-sonnet-5-5", "startedAt": \#(now - 30_000), "endedAt": \#(now - 1_000), "requests": \#(requests), "first": 1, "last": 1,
                        "input": 1, "written5m": 0, "written1h": 0, "read": 0, "output": 1}]}
            """#
    }

    static let expected = Spent(
        at: Date(timeIntervalSince1970: TimeInterval(now) / 1000), week: HubTests.week,
        dollars: ["claude-opus-5-5": 0.125, "claude-sonnet-5-5": 0.125],
        finished: [AgentRun(agent: "a1", model: "claude-sonnet-5-5", effort: "medium", startedAt: Date(timeIntervalSince1970: TimeInterval(now - 30_000) / 1000),
                            endedAt: Date(timeIntervalSince1970: TimeInterval(now - 1_000) / 1000), dollars: 0.25)])

    @Test("A post that spent hands the host what it spent at the hub's time, and a first post, an older copy's and one that spent nothing hand none")
    func hostIsTold() async throws {
        let told = Told<Spent>()
        try await withHub(at: Self.now, spent: { told.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.post(loaded: 5, cost: 0.5, a1: 0.125, ended: false)))
            poster.send(Caller.post(Self.post(loaded: 5, cost: 0.75, a1: 0.25, ended: true)))
            poster.send(Caller.post(Self.post(loaded: 4, cost: 0.875, a1: 0.25, ended: true)))
            poster.send(Caller.post(Self.post(loaded: 5, cost: 0.75, a1: 0.25, ended: true)))
            #expect(poster.answers(4).map(\.text) == [#"{"want":[]}"#, #"{"want":[]}"#, #"{"older":true,"want":[]}"#, #"{"want":[]}"#])
            #expect(told.all == [Self.expected])
        }
    }

    @Test("The answer to a post that carries work says that the app takes it, an older copy's too, and the host is handed its runs")
    func workIsTaken() async throws {
        let told = Told<Spent>()
        try await withHub(at: Self.now, spent: { told.add($0) }) { _, socket in
            let poster = Caller(socket)
            poster.send(Caller.post(Self.work(loaded: 5, requests: 1)))
            poster.send(Caller.post(Self.work(loaded: 4, requests: 2)))
            #expect(poster.answers(2).map(\.text) == [#"{"want":[],"work":true}"#, #"{"older":true,"want":[],"work":true}"#])
            #expect(told.all.map { $0.runs.map(\.requests) } == [[1], [2]])
            #expect(told.all.allSatisfy { $0.dollars.isEmpty && $0.week == HubTests.week })
        }
    }

    @Test("The app's hub passes what a post spent on to its host")
    func appHubPasses() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let told = Told<Spent>()
        let hub = await AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", spent: { told.add($0) })
        await hub.start()
        #expect(try await within { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        let poster = Caller(socket)
        poster.send(Caller.post(Self.post(loaded: 5, cost: 0.5, a1: 0.125, ended: false)))
        poster.send(Caller.post(Self.post(loaded: 5, cost: 0.75, a1: 0.25, ended: true)))
        #expect(poster.answers(2).count == 2)
        #expect(try await within { told.all.map(\.dollars) == [Self.expected.dollars] })
        await hub.stop()
    }
}
