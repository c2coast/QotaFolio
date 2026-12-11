import Foundation
import Kit

/// One HTTP request as it came over the socket: its method, its target with any query, and its body.
nonisolated struct Request: Equatable {
    var method: String
    var target: String
    var body: Data
}

/// The bytes of one connection, read into whole requests. The mod and `qota` speak HTTP/1.1 and size each
/// body by `Content-Length`, many requests on one connection. Two requests in one read are both returned,
/// and a request split over reads is returned once, when its last byte has come. Pure.
nonisolated struct Wire {
    /// The most a request's head may hold, its blank line included.
    static let headMost = 16 << 10
    /// The most a body may hold. The post of protocol 1 after the app's restart carries every agent, each with its
    /// hundred lines and its answer, which `ANSWER_MAX` in plugin/mod/room.ts cuts at 20 000 characters: thirty
    /// agents make 8 MB at the very most, and about 2 MB in English. A post of protocol 2 carries no answer.
    static let bodyMost = 32 << 20

    enum Refusal: Error, Equatable { case malformed, chunked, headTooLarge, bodyTooLarge }

    private var held: [UInt8] = []

    /// True while part of a request is held.
    var holdsPart: Bool { !held.isEmpty }

    mutating func read(_ bytes: some Collection<UInt8>) throws(Refusal) -> [Request] {
        held.append(contentsOf: bytes)
        var requests: [Request] = []
        var start = 0
        defer { held.removeFirst(start) }
        while let blank = held[start...].firstRange(of: [13, 10, 13, 10]) {
            guard blank.upperBound - start <= Self.headMost else { throw .headTooLarge }
            let (method, target, length) = try Self.head(held[start ..< blank.lowerBound])
            guard held.count - blank.upperBound >= length else { return requests }
            requests.append(Request(method: method, target: target, body: Data(held[blank.upperBound ..< blank.upperBound + length])))
            start = blank.upperBound + length
        }
        guard held.count - start <= Self.headMost else { throw .headTooLarge }
        return requests
    }

    /// The request line and the body's length, from a head without its blank line.
    private static func head(_ bytes: ArraySlice<UInt8>) throws(Refusal) -> (String, String, Int) {
        let lines = String(decoding: bytes, as: UTF8.self).split(separator: "\r\n", omittingEmptySubsequences: false)
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1.") else { throw .malformed }
        var length = 0
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { throw .malformed }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            switch line[..<colon].lowercased() {
            case "transfer-encoding": throw .chunked
            case "content-length":
                guard let n = Int(value), n >= 0 else { throw .malformed }
                guard n <= bodyMost else { throw .bodyTooLarge }
                length = n
            default: continue
            }
        }
        return (String(first[0]), String(first[1]), length)
    }
}

/// What a request asks, by its method and path. The first segment of the path is the protocol's version. The app
/// reads protocols 1 and 2, which differ only in the post: `room` is asked in version 1.
nonisolated enum Question: Equatable {
    /// `POST /v1/session`, or `POST /v2/session`, which says the whole Room: a session's post, still to be decoded.
    case session(Data, whole: Bool)
    /// `GET /v1/room`, with `agent=<number or name>` and `width=<columns>`, a width below 1 read as 1.
    case room(agent: String?, width: Int?)
    /// A path in a version this app does not read.
    case otherVersion
    case unknown

    init(_ request: Request) {
        let parts = URLComponents(string: request.target)
        let segments = (parts?.path ?? "").split(separator: "/")
        let query = parts?.queryItems ?? []
        func value(_ name: String) -> String? { query.last { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        switch (request.method, segments.first, segments.dropFirst().joined(separator: "/")) {
        case ("POST", "v1", "session"): self = .session(request.body, whole: false)
        case ("POST", "v2", "session"): self = .session(request.body, whole: true)
        case ("GET", "v1", "room"): self = .room(agent: value("agent"), width: value("width").flatMap { Int($0) }.map { max(1, $0) })
        case (_, let version?, _) where !["v1", "v2"].contains(version) && version.wholeMatch(of: /v[0-9]+/) != nil: self = .otherVersion
        default: self = .unknown
        }
    }
}

/// An answer: its status and its body, as plain text or as JSON.
nonisolated struct Response: Equatable {
    var status: Int
    var body: String
    var json = false

    static func text(_ body: String, status: Int = 200) -> Response { Response(status: status, body: body) }

    /// The answer to a post: protocol 1's bytes, or protocol 2's JSON, with sorted keys, as the head of Kit's
    /// `Said.swift` says it.
    static func taken(_ taken: Taken, refused: [SessionPost.Refused], whole: Bool) -> Response {
        guard whole else { return Response(status: 200, body: taken.fresh ? #"{"seat":"new"}"# : "{}", json: true) }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Strings, a list of them and a flag always encode.
        let body = try! encoder.encode(WholeAnswer(want: taken.want, refused: refused, older: taken.older))
        return Response(status: 200, body: String(decoding: body, as: UTF8.self), json: true)
    }

    static func refused(_ refusal: Wire.Refusal) -> Response {
        switch refusal {
        case .malformed, .chunked: .text("QotaFolio reads HTTP/1.1 with each body sized by Content-Length.\n", status: 400)
        case .headTooLarge: .text("A request's head holds at most 16 KB.\n", status: 400)
        case .bodyTooLarge: .text("A request's body holds at most 32 MB.\n", status: 400)
        }
    }

    /// `want` always, `refused` only when a row was skipped, each with its id or null, and `older` only when true.
    private struct WholeAnswer: Encodable {
        let want: [String]
        let refused: [SessionPost.Refused]
        let older: Bool

        private enum Key: String, CodingKey { case want, refused, older, id, why }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(want, forKey: .want)
            if older { try c.encode(true, forKey: .older) }
            guard !refused.isEmpty else { return }
            var rows = c.nestedUnkeyedContainer(forKey: .refused)
            for row in refused {
                var r = rows.nestedContainer(keyedBy: Key.self)
                if let id = row.id { try r.encode(id, forKey: .id) } else { try r.encodeNil(forKey: .id) }
                try r.encode(row.why, forKey: .why)
            }
        }
    }

    var bytes: [UInt8] {
        let reason = [200: "OK", 400: "Bad Request", 404: "Not Found", 410: "Gone"][status] ?? "Error"
        let type = json ? "application/json" : "text/plain; charset=utf-8"
        let body = Array(body.utf8)
        return Array("HTTP/1.1 \(status) \(reason)\r\ncontent-type: \(type)\r\ncontent-length: \(body.count)\r\n\r\n".utf8) + body
    }
}
