import Foundation
@testable import Hub
import Kit
@testable import QotaFolioKit
import Testing

/// The app's hold on the hub, as `AppContainer` uses it: start beside the runtime, stop at an ordinary termination.
@MainActor
@Suite("The app's hub")
struct AppHubTests {
    @Test("It answers on its socket from its start, and its stop removes the socket's file")
    func startAndStop() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", spent: { _ in })
        hub.start()
        hub.start()
        #expect(try await within { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        await hub.stop()
        #expect(!FileManager.default.fileExists(atPath: socket.path))
        #expect(Hub.askRoom(socket) == .notRunning)
    }

    @Test("A hub that cannot start leaves the app running, and stops as one that started")
    func cannotStart() async {
        let hub = AppHub(socket: URL(filePath: "/tmp/" + String(repeating: "p", count: 99)), subsystem: "net.c2coast.QotaFolio.tests", spent: { _ in })
        hub.start()
        await hub.stop()
    }

    @Test("The host is told of each post on the main actor, with the seat's week")
    func hostIsTold() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let told = Told<SessionWeek>()
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", posted: { told.add($0) }, spent: { _ in })
        hub.start()
        #expect(try await within { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        let poster = Caller(socket)
        poster.send(Caller.post(HubTests.limits(#"[{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00Z"}]"#)))
        #expect(poster.answers(1).count == 1)
        #expect(try await within { told.all == [.resets(HubTests.week)] })
        await hub.stop()
    }

    /// The ask blocks its thread, so it runs off the main actor, which the host's closure needs.
    @Test("A word typed after /deck reaches the host on the main actor, and the host's sentence comes back")
    func deck() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        var words: [DeckWord] = []
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", spent: { _ in }, deck: { word, process in
            words.append(word)
            return "process \(process.pid)"
        })
        hub.start()
        #expect(try await within { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        let heard = await Task.detached { Hub.ask(socket, "POST /v1/deck?say=off", within: hung) }.value
        #expect(heard == .answer(status: 200, text: "process \(getpid())"))
        #expect(words == [.off])
        await hub.stop()
    }

    /// Three processes post a session each, and the reader reads nothing until the third is answered. One caller is one
    /// process, so each session here is a child `nc`, as in the hub's test of a seat that ends.
    @Test("A reader that reads late gets the newest decks, with every change in them, and then each change after", .timeLimit(.minutes(1)))
    func newestDecks() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", spent: { _ in })
        var decks = hub.decks.makeAsyncIterator()
        hub.start()
        #expect(try await within { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        var children: [(Process, Pipe)] = []
        for id in ["s1", "s2", "s3"] {
            let child = Process()
            child.executableURL = URL(filePath: "/usr/bin/nc")
            child.arguments = ["-U", socket.path]
            let input = Pipe()
            child.standardInput = input
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            input.fileHandleForWriting.write(Data(Caller.post(HubTests.session(id, named: id)).utf8))
            children.append((child, input))
            #expect(try await within { Hub.askRoom(socket).text.contains("room · \(id) · ") })
        }
        let late = await decks.next()
        #expect(late?.map(\.session) == ["s1", "s2", "s3"], "the two values before it were dropped, and nothing they held is lost")
        children[1].1.fileHandleForWriting.write(Data(Caller.post(#"{"session": {"id": "s2", "focus": "focused"}, "agents": []}"#).utf8))
        let focused = await decks.next()
        #expect(focused?.map { "\($0.session) \($0.focus)" } == ["s1 unknown", "s2 focused", "s3 unknown"])
        for (child, _) in children {
            await end(child)
        }
        await hub.stop()
        var last: [Deck]? = nil
        while last?.isEmpty != true { last = await decks.next() }
        #expect(last == [])
    }
}
