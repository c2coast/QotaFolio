import Foundation
import Kit
import Testing

/// The deck of every session, as the hub hands them to the app. The recorded cases read `cards-3` and `cards-5`, whose
/// cards `DeckSmallRecordingsTests` works out by hand from their casts. The written cases use `Hand`'s clock.
@Suite("The decks of every session")
struct DecksTests {
    /// A session's post with no agent of its own beyond those given.
    static func post(_ id: String, teammate: String? = nil, focus: String? = nil, _ agents: String...) -> SessionPost {
        let said = [#""id": "\#(id)""#] + [teammate.map { #""teammate": "\#($0)""# }, focus.map { #""focus": "\#($0)""# }].compactMap { $0 }
        let json = #"{"session": {\#(said.joined(separator: ", "))}, "agents": [\#(agents.joined(separator: ","))]}"#
        return try! JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
    }

    /// A lead's row for its teammate `mate`, in a pane of its own, as Claude Code's list gives it.
    static let mate = #"{"id": "mate@team", "kind": "pane", "name": "mate", "status": "running", "startedAt": \#(Hand.at(1))}"#

    @Test("Two sessions from recorded posts: one deck each, in the order of their ids, each with its own cards and no focus said")
    func twoRecordedSessions() throws {
        var room = Room()
        let three = try RoomContractTests.recorded("cards-3")
        var five = try RoomContractTests.recorded("cards-5")
        for n in five.indices { five[n].body.session.id = "session-2" }
        for post in three[..<8] { _ = room.take(post.body, from: 1000, at: post.at) }
        for post in five[..<22] { _ = room.take(post.body, from: 2000, at: post.at) }
        let decks = room.decks(after: Decks(), at: five[21].at).all
        #expect(decks.map(\.session) == ["session-1", "session-2"])
        #expect(decks.map(\.focus) == [.unknown, .unknown])
        #expect(decks[0].cards.cards.map(\.name) == ["Time each step of the export", "Read the exporter code", "Check what the docs say about batching"])
        #expect(decks[1].cards.cards.map(\.name) == ["Draft the 2.4 changelog", "Run the unit tests", "Run the style check", "Update the install guide", "Watch the staging build"])
        #expect(decks[0].cards.cards.allSatisfy { $0.key.hasPrefix("session-1/") })
        #expect(decks[1].cards.cards.allSatisfy { $0.key.hasPrefix("session-2/") })
    }

    @Test("A room's focus: focused when its lead or a pane says so, else blurred when one says so, else unknown")
    func focus() {
        var room = Room()
        func focus() -> [String: Focus] {
            Dictionary(uniqueKeysWithValues: room.decks(after: Decks(), at: Hand.at(60)).all.map { ($0.session, $0.focus) })
        }
        _ = room.take(Self.post("lead", focus: "blurred", Self.mate), from: 10, at: Hand.at(1))
        _ = room.take(Self.post("solo"), from: 20, at: Hand.at(1))
        #expect(focus() == ["lead": .blurred, "solo": .unknown])
        _ = room.take(Self.post("pane", teammate: "mate@team", focus: "focused"), from: 11, at: Hand.at(2))
        #expect(focus() == ["lead": .focused, "solo": .unknown], "the pane's room is its lead's")
        _ = room.take(Self.post("pane", teammate: "mate@team"), from: 11, at: Hand.at(3))
        _ = room.take(Self.post("solo", focus: "focused"), from: 20, at: Hand.at(3))
        #expect(focus() == ["lead": .blurred, "solo": .focused])
        _ = room.take(Self.post("lead", focus: "sideways", Self.mate), from: 10, at: Hand.at(4))
        #expect(focus() == ["lead": .unknown, "solo": .focused], "a word the reader does not know is unknown")
        room.end(10)
        #expect(focus() == ["pane": .unknown, "solo": .focused], "a pane whose lead ended leads a room of its own")
    }

    @Test("The lead's focus is the lead seat's alone: a teammate's pane with the focus is the room's, not the lead's")
    func leadFocus() {
        var room = Room()
        func focus() -> [String] {
            room.decks(after: Decks(), at: Hand.at(60)).all.map { "\($0.session) \($0.focus) \($0.leadFocus)" }
        }
        _ = room.take(Self.post("lead", focus: "focused", Self.mate), from: 10, at: Hand.at(1))
        _ = room.take(Self.post("pane", teammate: "mate@team", focus: "blurred"), from: 11, at: Hand.at(1))
        #expect(focus() == ["lead focused focused"])
        // The person clicks into the teammate's pane: the lead says blurred, the teammate focused.
        _ = room.take(Self.post("lead", focus: "blurred", Self.mate), from: 10, at: Hand.at(2))
        _ = room.take(Self.post("pane", teammate: "mate@team", focus: "focused"), from: 11, at: Hand.at(2))
        #expect(focus() == ["lead focused blurred"])
        _ = room.take(Self.post("lead", Self.mate), from: 10, at: Hand.at(3))
        #expect(focus() == ["lead focused unknown"], "a lead that says nothing of its focus")
    }

    /// A post as the hub hands it to the Room: with the process that sent it, as the kernel says it.
    static func post(_ id: String, teammate: String? = nil, by process: ProcessStamp, _ agents: String...) -> SessionPost {
        var post = post(id, teammate: teammate, agents.joined(separator: ","))
        post.session.process = process
        return post
    }

    static let lead = ProcessStamp(pid: 10, started: 1_796_911_200_000_010)
    static let pane = ProcessStamp(pid: 11, started: 1_796_911_260_000_011)
    static let solo = ProcessStamp(pid: 20, started: 1_796_911_200_000_020)

    @Test("A session is known by its lead's process: a pane's deck and its lead's are one, until the lead ends")
    func process() {
        var room = Room()
        func decks() -> [String: ProcessStamp?] {
            Dictionary(uniqueKeysWithValues: room.decks(after: Decks(), at: Hand.at(60)).all.map { ($0.session, $0.process) })
        }
        #expect(room.lead(of: 11) == nil, "it holds no seat")
        _ = room.take(Self.post("pane", teammate: "mate@team", by: Self.pane), from: 11, at: Hand.at(1))
        #expect(room.lead(of: 11) == Self.pane, "no lead has named it yet")
        _ = room.take(Self.post("lead", by: Self.lead, Self.mate), from: 10, at: Hand.at(2))
        _ = room.take(Self.post("solo", by: Self.solo), from: 20, at: Hand.at(2))
        #expect([10, 11, 20].map { room.lead(of: $0) } == [Self.lead, Self.lead, Self.solo])
        #expect(decks() == ["lead": Self.lead, "solo": Self.solo])
        room.end(10)
        #expect(room.lead(of: 10) == nil)
        #expect(room.lead(of: 11) == Self.pane)
        #expect(decks() == ["pane": Self.pane, "solo": Self.solo])
    }

    @Test("A post cannot say which process sent it, and a session whose process is not known has none on its deck")
    func processIsNotSaid() throws {
        let json = #"{"session": {"id": "s", "process": {"pid": 10, "started": 5}, "started": 5, "pid": 10}, "agents": []}"#
        let post = try JSONDecoder().decode(SessionPost.self, from: Data(json.utf8))
        #expect(post.session.process == nil)
        var room = Room()
        _ = room.take(post, from: 10, at: Hand.at(1))
        #expect(room.lead(of: 10) == nil)
        #expect(room.decks(after: Decks(), at: Hand.at(1)).all.map(\.process) == [nil])
    }

    /// Each change of the Room that a deck could miss: a post, a focus, a pane that joins, a new agent, an agent that
    /// leaves, a seat that ends, and a new session in a process that held another.
    @Test("The decks made after the last are always the decks made anew")
    func keptDecksAreTrue() {
        var room = Room()
        var last = Decks()
        var changes = 0
        func check(_ what: String) {
            let kept = room.decks(after: last, at: Hand.at(60)).all
            let anew = room.decks(after: Decks(), at: Hand.at(60)).all
            #expect(kept == anew, "\(what)")
            #expect(kept != last.all, "\(what) changes a deck")
            last = room.decks(after: last, at: Hand.at(60))
            changes += 1
        }
        _ = room.take(Self.post("s1", Hand.main, Hand.agent("a1"), Self.mate), from: 10, at: Hand.at(1))
        _ = room.take(Self.post("s2", Hand.main, Hand.agent("b1", status: "finished", phase: "ended")), from: 20, at: Hand.at(1))
        check("two sessions")
        _ = room.take(Self.post("s2", focus: "focused", Hand.main, Hand.agent("b1", status: "finished", phase: "ended")), from: 20, at: Hand.at(2))
        check("a focus")
        _ = room.take(Self.post("p1", teammate: "mate@team", Hand.main, Hand.agent("c1")), from: 11, at: Hand.at(3))
        check("a pane that joins")
        _ = room.take(Self.post("s1", Hand.main, Hand.agent("a1"), Hand.agent("a2", started: 4), Self.mate), from: 10, at: Hand.at(4))
        check("a new agent")
        let left = room.leave(at: Hand.at(31) + 600_000)
        #expect(left)
        check("an agent that leaves")
        room.end(11)
        check("a seat that ends")
        _ = room.take(Self.post("s3", Hand.main), from: 10, at: Hand.at(5))
        check("a new session in a process")
        #expect(last.all.map(\.session) == ["s2", "s3"])
        #expect(changes == 7)
    }

    @Test("An ended agent leaves ten minutes after it ended, when the hub says the time, and not a millisecond before")
    func leave() {
        // a1 ended 30 seconds after it started, at second 31.
        var room = Room()
        _ = room.take(Self.post("s1", Hand.main, Hand.agent("a1", status: "finished", phase: "ended"), Hand.agent("a2")), from: 10, at: Hand.at(40))
        let gone = Hand.at(31) + 600_000
        #expect(room.nextLeave == gone)
        let early = room.leave(at: gone - 1)
        #expect(!early)
        #expect(room.decks(after: Decks(), at: gone - 1).all.first?.cards.cards.map(\.key) == ["s1/a1", "s1/a2"])
        let left = room.leave(at: gone)
        #expect(left)
        #expect(room.decks(after: Decks(), at: gone).all.first?.cards.cards.map(\.key) == ["s1/a2"])
        #expect(room.nextLeave == nil)
        room.end(10)
        #expect(room.decks(after: Decks(), at: gone).all.isEmpty)
    }
}
