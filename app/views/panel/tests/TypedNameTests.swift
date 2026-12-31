@testable import QotaFolioKit
import Testing

/// What the rename question makes of what is typed. What comes of a name that is saved is held by `AccountPressesTests`.
@Suite("The name typed in the rename question")
struct TypedNameTests {
    @Test("A name that is empty or only spaces cannot be saved, and the question asks for one", arguments: ["", " ", "  \t ", "\n"])
    func empty(typed: String) {
        #expect(!TypedName(typed).canBeSaved)
        #expect(TypedName(typed).lacks == "Enter an account name.")
    }

    @Test("Any other name can be saved, without the spaces round it, and the question asks for nothing", arguments: [
        ("Work", "Work"), ("  Work ", "Work"), ("Work at home", "Work at home"), (" . ", "."),
    ])
    func name(typed: String, saved: String) {
        #expect(TypedName(typed).canBeSaved)
        #expect(TypedName(typed).trimmed == saved)
        #expect(TypedName(typed).lacks == nil)
    }
}
