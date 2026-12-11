import Foundation
@testable import DeckWindow
import Testing

/// The bytes are written by hand: JSON with sorted keys, and a number that is whole written without a point.
@Suite("The memory of the Deck's place")
struct MemoryTests {
    static let ownerPlace = PlaceTests.place(50, 20, 400, 120)
    static let window = #"{"places":{"window":{"dx":50,"dy":20,"height":120,"width":400}}}"#
    /// A later build's kind, `room`, which this build does not know, beside a window place.
    static let withRoom = #"{"places":{"room":{"cell":[1,2],"id":"x","none":null,"on":true},"window":{"dx":1,"dy":2,"height":4,"width":3}}}"#

    static func bytes(_ memory: DeckMemory) -> String {
        String(decoding: memory.stored, as: UTF8.self)
    }

    @Test("The key is one key, with the version in it")
    func key() {
        #expect(DeckMemory.key == "deck.places.v1")
    }

    @Test("An empty memory stores an empty list of places, and has no place for any kind")
    func empty() {
        let memory = DeckMemory()
        #expect(Self.bytes(memory) == #"{"places":{}}"#)
        #expect(memory[.window] == nil)
    }

    @Test("A place for the window kind is stored as these bytes, and read back from them")
    func windowBytes() {
        var memory = DeckMemory()
        memory[.window] = Self.ownerPlace
        #expect(Self.bytes(memory) == Self.window)
        #expect(DeckMemory(stored: Data(Self.window.utf8))[.window] == Self.ownerPlace)
        #expect(DeckMemory(stored: memory.stored) == memory)
    }

    @Test("Setting no place goes home, and the stored value says no place")
    func goesHome() {
        var memory = DeckMemory(stored: Data(Self.window.utf8))
        memory[.window] = nil
        #expect(Self.bytes(memory) == #"{"places":{}}"#)
    }

    @Test("No value and a value that is no memory are a memory at home")
    func unreadable() {
        #expect(DeckMemory(stored: nil) == DeckMemory())
        #expect(DeckMemory(stored: Data("not json".utf8)) == DeckMemory())
        #expect(DeckMemory(stored: Data("[1,2]".utf8)) == DeckMemory())
        #expect(DeckMemory(stored: Data(#"{"places":3}"#.utf8)) == DeckMemory())
    }

    @Test("A kind this build does not know is kept, and written back as it was found")
    func unknownKindKept() {
        let memory = DeckMemory(stored: Data(Self.withRoom.utf8))
        #expect(memory[.window] == PlaceTests.place(1, 2, 3, 4))
        #expect(Self.bytes(memory) == Self.withRoom)
    }

    @Test("A place given and a place forgotten leave the kind this build does not know where it was")
    func unknownKindSurvivesChanges() {
        var memory = DeckMemory(stored: Data(Self.withRoom.utf8))
        memory[.window] = Self.ownerPlace
        #expect(Self.bytes(memory) == #"{"places":{"room":{"cell":[1,2],"id":"x","none":null,"on":true},"window":{"dx":50,"dy":20,"height":120,"width":400}}}"#)
        memory[.window] = nil
        #expect(Self.bytes(memory) == #"{"places":{"room":{"cell":[1,2],"id":"x","none":null,"on":true}}}"#)
    }

    @Test("A window entry that cannot be read is no place, is kept, and gives way to the place the owner gives")
    func unreadableEntry() {
        for entry in [#"{"dx":1}"#, #"{"dx":1,"dy":2,"height":0,"width":3}"#, #""text""#, "null"] {
            let stored = #"{"places":{"window":\#(entry)}}"#
            var memory = DeckMemory(stored: Data(stored.utf8))
            #expect(memory[.window] == nil)
            #expect(Self.bytes(memory) == stored)
            memory[.window] = Self.ownerPlace
            #expect(Self.bytes(memory) == Self.window)
        }
    }

    @Test("Fractions come back as they went")
    func fractions() {
        var memory = DeckMemory()
        memory[.window] = PlaceTests.place(-12.5, 0.25, 400.75, 120)
        #expect(Self.bytes(memory) == #"{"places":{"window":{"dx":-12.5,"dy":0.25,"height":120,"width":400.75}}}"#)
        #expect(DeckMemory(stored: memory.stored) == memory)
    }
}
