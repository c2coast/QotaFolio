import ITerm2
@testable import DeckWindow
import Testing

@Suite("The Deck's level")
struct LevelTests {
    static let window = WindowNumber(101)

    @Test("Floating while iTerm2 is the active app and no other window of its covers the Deck")
    func floating() {
        #expect(DeckLevel.of(itermIsActive: true, covered: false, window: Self.window) == .floating)
    }

    @Test("Normal, just above its window, while another app is active")
    func otherApp() {
        #expect(DeckLevel.of(itermIsActive: false, covered: false, window: Self.window) == .normal(above: Self.window))
    }

    @Test("Normal, just above its window, while another iTerm2 window covers the Deck")
    func covered() {
        #expect(DeckLevel.of(itermIsActive: true, covered: true, window: Self.window) == .normal(above: Self.window))
    }

    @Test("Normal, just above its window, while another app is active and another iTerm2 window covers the Deck")
    func both() {
        #expect(DeckLevel.of(itermIsActive: false, covered: true, window: Self.window) == .normal(above: Self.window))
    }
}
