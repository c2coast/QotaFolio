@testable import QotaFolioKit
import Testing

/// What stands in the slot under the panel's questions and under the form of a sign-in, which has nothing that its field lacks to
/// say. When a name lacks something is held by `TypedNameTests`.
@Suite("The sentence under a question")
struct SlotSentenceTests {
    static let refused = "QotaFolio is quitting, so nothing was changed.", lacks = "Enter an account name."

    @Test("A refusal stands before what the field lacks, with a warning sign and in the first ink", arguments: [nil, lacks])
    func refusal(lacks: String?) {
        let slot = SlotSentence(refusal: Self.refused, lacks: lacks)
        #expect(slot.words == Self.refused && slot.sign == "exclamationmark.triangle.fill" && slot.ink == .primary && slot.isThere)
    }

    @Test("What the field lacks stands there when nothing was refused, with a pencil and in the second ink")
    func lack() {
        let slot = SlotSentence(refusal: nil, lacks: Self.lacks)
        #expect(slot.words == Self.lacks && slot.sign == "pencil" && slot.ink == .secondary && slot.isThere)
    }

    /// An empty text would take the slot's two lines with it.
    @Test("With neither, the slot is a space that is not drawn and that VoiceOver does not meet")
    func neither() {
        let slot = SlotSentence(refusal: nil)
        #expect(slot.words == " " && !slot.isThere)
    }
}
