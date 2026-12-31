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
    /// The most a body may hold. The largest post is the first after the app's restart, which carries every agent's
    /// hundred lines, each line at most 400 characters (`SAID_MAX` in plugin/mod/lines.ts): thirty agents make about
    /// 1.5 MB in English, and under 4 MB when each character takes three bytes, as `HubTests.largestPost` sends.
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
/// reads a post in version 2, as the head of Kit's `Said.swift` says, and `room`, `health`, `deck` and `estimate` in version 1.
nonisolated enum Question: Equatable {
    /// `POST /v2/session`: a session's post, still to be decoded.
    case session(Data)
    /// `GET /v1/room`, with `agent=<number or name>` and `width=<columns>`, a width below 1 read as 1.
    case room(agent: String?, width: Int?)
    /// `GET /v1/health`: the Health list's text, which the app writes from what it knows of itself.
    case health
    /// `POST /v1/deck`, with `say=on`, `say=off`, or no `say`: what a person typed after `/deck` in the session that
    /// asks. Nil when it is none of these.
    case deck(DeckWord?)
    /// `POST /v1/estimate`: what a laid-out body of work is likely to take, or how a kept estimate stands. Kit's `EstimateAsk` reads the body.
    case estimate(Data)
    /// A question this app no longer reads, or reads in no version it knows: `POST /v1/session`, the post of
    /// protocol 1, or a path in a version that is neither 1 nor 2.
    case gone
    case unknown

    init(_ request: Request) {
        let parts = URLComponents(string: request.target)
        let segments = (parts?.path ?? "").split(separator: "/")
        let query = parts?.queryItems ?? []
        func value(_ name: String) -> String? { query.last { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        switch (request.method, segments.first, segments.dropFirst().joined(separator: "/")) {
        case ("POST", "v2", "session"): self = .session(request.body)
        case ("GET", "v1", "room"): self = .room(agent: value("agent"), width: value("width").flatMap { Int($0) }.map { max(1, $0) })
        case ("GET", "v1", "health"): self = .health
        case ("POST", "v1", "deck"): self = .deck(DeckWord(value("say")))
        case ("POST", "v1", "estimate"): self = .estimate(request.body)
        case ("POST", "v1", "session"): self = .gone
        case (_, let version?, _) where !["v1", "v2"].contains(version) && version.wholeMatch(of: /v[0-9]+/) != nil: self = .gone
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

    static func estimate(_ answer: EstimateAnswer) -> Response {
        switch answer {
        case .said(let text): .text(text)
        case .refused(let why): .text(why, status: 400)
        case .failed(let why): .text(why, status: 500)
        }
    }

    /// The answer to a post: JSON, with sorted keys, as the head of Kit's `Said.swift` says it.
    static func taken(_ taken: Taken, refused: [SessionPost.Refused]) -> Response {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        // Strings, a list of them and two flags always encode.
        let body = try! encoder.encode(WholeAnswer(want: taken.want, refused: refused, older: taken.older, work: taken.work))
        return Response(status: 200, body: String(decoding: body, as: UTF8.self), json: true)
    }

    static func refused(_ refusal: Wire.Refusal) -> Response {
        switch refusal {
        case .malformed, .chunked: .text("QotaFolio reads HTTP/1.1 with each body sized by Content-Length.\n", status: 400)
        case .headTooLarge: .text("A request's head holds at most 16 KB.\n", status: 400)
        case .bodyTooLarge: .text("A request's body holds at most 32 MB.\n", status: 400)
        }
    }

    private struct WholeAnswer: Encodable {
        let want: [String]
        let refused: [SessionPost.Refused]
        let older: Bool
        let work: Bool

        private enum Key: String, CodingKey { case want, refused, older, work, id, why }

        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: Key.self)
            try c.encode(want, forKey: .want)
            if older { try c.encode(true, forKey: .older) }
            if work { try c.encode(true, forKey: .work) }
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
        let reason = [200: "OK", 400: "Bad Request", 404: "Not Found", 410: "Gone", 500: "Internal Server Error"][status] ?? "Error"
        let type = json ? "application/json" : "text/plain; charset=utf-8"
        let body = Array(body.utf8)
        return Array("HTTP/1.1 \(status) \(reason)\r\ncontent-type: \(type)\r\ncontent-length: \(body.count)\r\n\r\n".utf8) + body
    }
}
