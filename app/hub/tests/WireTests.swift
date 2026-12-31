import Foundation
@testable import Hub
import Testing

/// The wire alone: bytes in, whole requests out, each read handed over as the socket gave it.
@Suite("The hub's wire")
struct WireTests {
    static let post = "POST /v2/session HTTP/1.1\r\nhost: qotafolio\r\nContent-Length: 2\r\n\r\n{}"
    static let ask = "GET /v1/room HTTP/1.1\r\nhost: qotafolio\r\n\r\n"

    @Test("Two requests in one read are both read")
    func twoInOneRead() throws {
        var wire = Wire()
        #expect(try wire.read(Array((Self.post + Self.ask).utf8)) == [
            Request(method: "POST", target: "/v2/session", body: Data("{}".utf8)),
            Request(method: "GET", target: "/v1/room", body: Data()),
        ])
        #expect(!wire.holdsPart)
    }

    @Test("A request over two reads is read once, when its last byte has come")
    func oneOverTwoReads() throws {
        for cut in [10, Self.post.utf8.count - 1] {
            var wire = Wire()
            let bytes = Array(Self.post.utf8)
            #expect(try wire.read(bytes[..<cut]) == [])
            #expect(wire.holdsPart)
            #expect(try wire.read(bytes[cut...]) == [Request(method: "POST", target: "/v2/session", body: Data("{}".utf8))])
            #expect(!wire.holdsPart)
        }
    }

    @Test("A chunked body, a head over 16 KB, a body over 32 MB and a line that is not HTTP are refused")
    func refusals() {
        var wire = Wire()
        #expect(throws: Wire.Refusal.chunked) { try wire.read(Array("POST /v2/session HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)) }
        wire = Wire()
        let header = "x-long: " + String(repeating: "a", count: 16 << 10)
        #expect(throws: Wire.Refusal.headTooLarge) { try wire.read(Array("GET /v1/room HTTP/1.1\r\n\(header)".utf8)) }
        wire = Wire()
        #expect(throws: Wire.Refusal.headTooLarge) { try wire.read(Array("GET /v1/room HTTP/1.1\r\n\(header)\r\n\r\n".utf8)) }
        wire = Wire()
        #expect(throws: Wire.Refusal.bodyTooLarge) { try wire.read(Array("POST /v2/session HTTP/1.1\r\ncontent-length: 33554433\r\n\r\n".utf8)) }
        wire = Wire()
        #expect(throws: Wire.Refusal.malformed) { try wire.read(Array("hello\r\n\r\n".utf8)) }
    }

    @Test("The path asks the question: a session's post, the room with its agent and width, a person's word to the Deck, an estimate, a post of protocol 1 or another version, or nothing known")
    func questions() {
        func asked(_ method: String, _ target: String) -> Question { Question(Request(method: method, target: target, body: Data("{}".utf8))) }
        #expect(asked("POST", "/v2/session") == .session(Data("{}".utf8)))
        #expect(asked("POST", "/v1/session") == .gone)
        #expect(asked("GET", "/v1/room") == .room(agent: nil, width: nil))
        #expect(asked("GET", "/v1/room?agent=Probe%20the%20socket&width=80") == .room(agent: "Probe the socket", width: 80))
        #expect(asked("GET", "/v1/room?agent=&width=wide") == .room(agent: nil, width: nil))
        #expect(asked("GET", "/v1/room?width=0") == .room(agent: nil, width: 1))
        #expect(asked("GET", "/v1/room?width=-9223372036854775808") == .room(agent: nil, width: 1))
        #expect(asked("POST", "/v1/deck") == .deck(.flip))
        #expect(asked("POST", "/v1/deck?say=on") == .deck(.on))
        #expect(asked("POST", "/v1/deck?say=off") == .deck(.off))
        #expect(asked("POST", "/v1/deck?say=turn%20it%20off") == .deck(nil))
        #expect(asked("GET", "/v1/deck") == .unknown)
        #expect(asked("POST", "/v1/estimate") == .estimate(Data("{}".utf8)))
        #expect(asked("GET", "/v1/estimate") == .unknown)
        #expect(asked("POST", "/v2/estimate") == .unknown)
        #expect(asked("GET", "/v2/room") == .unknown)
        #expect(asked("GET", "/v2/session") == .unknown)
        #expect(asked("GET", "/v3/room") == .gone)
        #expect(asked("POST", "/v17/session") == .gone)
        #expect(asked("GET", "/v1/doctor") == .unknown)
        #expect(asked("GET", "/v1/session") == .unknown)
        #expect(asked("GET", "/") == .unknown)
    }
}
