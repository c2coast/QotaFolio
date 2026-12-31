import Foundation
import Hub
import Kit

/// `tools/estimate --hub`: a request for an estimate as a Claude's tool makes it, to the hub of the app or of `tools/hub` on a socket. It measures the files that the
/// layouts name, by their size alone, posts the layouts as they were written, and prints the answer. The hub finds who asks by this process's ancestors, so an
/// estimate is kept for the session that this runs beneath.
struct HubRequest {
    /// The layout, and the one that it is a change of, each as its JSON.
    var layout: Data?, first: Data?
    /// The first layout's number, and the number of an estimate that is asked for again.
    var firstNumber: Int?, number: Int?
    var isOver: Bool?, isMeasured = false, agent: String?

    func body(_ sizes: FileSizes = FileSizes()) throws -> Data {
        var body: [String: Any] = [:]
        func object(_ json: Data) throws -> Any { try JSONSerialization.jsonObject(with: json) }
        if let layout { body["layout"] = try object(layout) }
        if let number {
            body["number"] = number
        } else {
            body["files"] = sizes.found(at: Set(try [layout, first].compactMap(\.self).flatMap { try Takeoff(json: $0).paths })).mapValues(Self.said)
        }
        if let first { body["beside"] = try ["layout": object(first)].merging(firstNumber.map { ["number": $0] } ?? [:]) { one, _ in one } }
        if let isOver { body["over"] = isOver }
        if isMeasured { body["measure"] = true }
        if let agent { body["agent"] = agent }
        return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func said(_ found: NamedFiles.Found) -> Any {
        switch found {
        case .file(let bytes): bytes
        case .folder(let files): files
        case .missing: NSNull()
        }
    }

    /// Prints the answer, and ends the tool with status 1 and the reason when there is none.
    func send(to socket: URL) throws {
        switch Hub.askEstimate(socket, try body()) {
        case .answer(200, let text): print(text)
        case .answer(404, _): EstimateTool.fail("The app at \(socket.path) is older than this question.\n")
        case .answer(_, let why): EstimateTool.fail(why + "\n")
        case .notRunning: EstimateTool.fail("Nothing answers at \(socket.path).\n")
        case .silent: EstimateTool.fail("No answer came in time from \(socket.path).\n")
        case .failed(let errno): EstimateTool.fail("\(socket.path): \(String(cString: strerror(errno)))\n")
        }
    }
}
