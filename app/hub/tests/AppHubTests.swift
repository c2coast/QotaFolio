import Foundation
@testable import Hub
import Kit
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
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests")
        hub.start()
        hub.start()
        #expect(try await within(.seconds(2)) { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        await hub.stop()
        #expect(!FileManager.default.fileExists(atPath: socket.path))
        #expect(Hub.askRoom(socket) == .notRunning)
    }

    @Test("A hub that cannot start leaves the app running, and stops as one that started")
    func cannotStart() async {
        let hub = AppHub(socket: URL(filePath: "/tmp/" + String(repeating: "p", count: 99)), subsystem: "net.c2coast.QotaFolio.tests")
        hub.start()
        await hub.stop()
    }

    @Test("The host is told of each post on the main actor, with the seat's week")
    func hostIsTold() async throws {
        let folder = URL(filePath: NSTemporaryDirectory()).appending(path: "apphub-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let socket = folder.appending(path: "h.sock")
        let told = Told()
        let hub = AppHub(socket: socket, subsystem: "net.c2coast.QotaFolio.tests", posted: { told.add($0) })
        hub.start()
        #expect(try await within(.seconds(2)) { Hub.askRoom(socket) == .answer(status: 200, text: HubTests.empty) })
        let poster = Caller(socket)
        poster.send(Caller.post(HubTests.limits(#"[{"kind": "seven_day", "resetsAt": "2026-12-13T10:00:00Z"}]"#)))
        #expect(poster.answers(1).count == 1)
        #expect(try await within(.seconds(2)) { told.all == [.resets(HubTests.week)] })
        await hub.stop()
    }
}
