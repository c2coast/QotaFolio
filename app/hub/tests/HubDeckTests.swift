import Darwin
import Foundation
@testable import Hub
import Kit
import Testing

/// `POST /v1/deck`: the hub hands its host the word a person typed and the process whose Deck it is for, and carries
/// the sentence back. This test's own process is the caller, so its id is the one the kernel gives the hub.
@Suite("The hub's deck route")
struct HubDeckTests {
    struct Press: Equatable, Sendable {
        let process: ProcessStamp
        let word: DeckWord
    }

    static func ask(_ socket: URL, _ target: String) -> Heard { Hub.ask(socket, "POST \(target)", within: hung) }

    @Test("Each word reaches the host with the process that asked, and the host's sentence is the whole answer")
    func words() async throws {
        let pressed = Told<Press>()
        try await withHub(at: HubTests.now, deck: { process, word in
            pressed.add(Press(process: process, word: word))
            return "a sentence for \(word)"
        }) { _, socket in
            #expect(Self.ask(socket, "/v1/deck") == .answer(status: 200, text: "a sentence for flip"))
            #expect(Self.ask(socket, "/v1/deck?say=on") == .answer(status: 200, text: "a sentence for on"))
            #expect(Self.ask(socket, "/v1/deck?say=off") == .answer(status: 200, text: "a sentence for off"))
        }
        #expect(pressed.all.map(\.word) == [.flip, .on, .off])
        #expect(pressed.all.map(\.process.pid) == [getpid(), getpid(), getpid()])
    }

    @Test("Any other word is answered with what /deck takes, and the host hears nothing")
    func otherWord() async throws {
        let pressed = Told<Press>()
        try await withHub(at: HubTests.now, deck: { pressed.add(Press(process: $0, word: $1)); return "taken" }) { _, socket in
            #expect(Self.ask(socket, "/v1/deck?say=toggle") == .answer(status: 200, text: "Type /deck, /deck on or /deck off."))
        }
        #expect(pressed.all.isEmpty)
    }

    @Test("A hub with no host for it answers 404, as to a question it does not know")
    func noHost() async throws {
        try await withHub(at: HubTests.now) { _, socket in
            #expect(Self.ask(socket, "/v1/deck?say=on") == .answer(status: 404, text: "QotaFolio has no question POST /v1/deck?say=on.\n"))
        }
    }

    /// The host is slow over the first word only, so an answer that did not wait its turn would come first.
    @Test("Two words on one connection are taken and answered in the order they came")
    func order() async throws {
        let pressed = Told<DeckWord>()
        try await withHub(at: HubTests.now, deck: { _, word in
            if word == .on { try? await Task.sleep(for: .milliseconds(150)) }
            pressed.add(word)
            return "\(word)"
        }) { _, socket in
            let caller = Caller(socket)
            caller.send(Caller.post("", to: "/v1/deck?say=on") + Caller.post("", to: "/v1/deck?say=off"))
            #expect(caller.answers(2) == [.answer(status: 200, text: "on"), .answer(status: 200, text: "off")])
        }
        #expect(pressed.all == [.on, .off])
    }

    /// This process posts as the lead, whose list names a teammate in a pane, and a child `nc` posts as that teammate.
    @Test("A word typed in a teammate's pane is for its lead's process, which the lead's deck names", .timeLimit(.minutes(1)))
    func teammate() async throws {
        let pressed = Told<Press>(), told = Told<[Deck]>()
        try await withHub(at: HubTests.now, changed: { told.add($0) }, deck: { pressed.add(Press(process: $0, word: $1)); return "taken" }) { _, socket in
            let lead = Caller(socket)
            lead.send(Caller.post(#"{"session": {"id": "lead"}, "agents": [{"id": "mate@team", "kind": "pane", "status": "running", "startedAt": \#(HubTests.now)}]}"#))
            #expect(lead.answers(1).count == 1)
            let pane = Process()
            pane.executableURL = URL(filePath: "/usr/bin/nc")
            pane.arguments = ["-U", socket.path]
            let input = Pipe()
            pane.standardInput = input
            pane.standardOutput = FileHandle.nullDevice
            try pane.run()
            input.fileHandleForWriting.write(Data((Caller.post(#"{"session": {"id": "pane", "teammate": "mate@team"}, "agents": []}"#)
                    + Caller.post("", to: "/v1/deck")).utf8))
            #expect(try await within { pressed.all.count == 1 })
            #expect(Self.ask(socket, "/v1/deck?say=off") == .answer(status: 200, text: "taken"))
            await end(pane)
        }
        let deck = try #require(told.all.first?.first)
        let process = try #require(deck.process)
        #expect(process.pid == getpid())
        #expect(pressed.all == [Press(process: process, word: .flip), Press(process: process, word: .off)])
    }

    @Test("A process's stamp says when it started, on the Mac's clock, stays the same while it lives, and is nobody's once it has ended")
    func stamp() async throws {
        func microseconds() -> Int64 { Int64(Date().timeIntervalSince1970 * 1_000_000) }
        let child = Process()
        child.executableURL = URL(filePath: "/bin/sleep")
        child.arguments = ["60"]
        let before = microseconds()
        try child.run()
        let after = microseconds()
        let stamp = try #require(ProcessTable.stamp(of: child.processIdentifier))
        #expect(stamp.pid == child.processIdentifier)
        #expect((before ... after).contains(stamp.started), "\(before) \(stamp.started) \(after)")
        #expect(ProcessTable.stamp(of: child.processIdentifier) == stamp)
        await end(child)
        #expect(ProcessTable.stamp(of: stamp.pid) != stamp)
    }
}
