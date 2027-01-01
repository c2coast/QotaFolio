import AppKit
@testable import QotaFolioKit
import Testing

/// Which click on the batteries opens the panel and which their menu, each row worked by hand from the event that came last.
@Suite("Which click on the batteries is which")
struct StatusItemClickTests {
    @Test("The left button let go is the panel's, with Shift, Option or Command down too", arguments: [[], .shift, .option, .command] as [NSEvent.ModifierFlags])
    func left(modifiers: NSEvent.ModifierFlags) {
        #expect(StatusItemClick((.leftMouseUp, modifiers)) == .panel)
    }

    @Test("The right button let go is the menu's, whatever is down", arguments: [[], .control, .command] as [NSEvent.ModifierFlags])
    func right(modifiers: NSEvent.ModifierFlags) {
        #expect(StatusItemClick((.rightMouseUp, modifiers)) == .menu)
    }

    @Test("A click with Control down is the menu's, with another key down beside it too", arguments: [.control, [.control, .shift]] as [NSEvent.ModifierFlags])
    func control(modifiers: NSEvent.ModifierFlags) {
        #expect(StatusItemClick((.leftMouseUp, modifiers)) == .menu)
    }

    @Test("Any other event is the panel's: the right button pressed and not let go, and a key", arguments: [NSEvent.EventType.rightMouseDown, .keyDown])
    func another(type: NSEvent.EventType) {
        #expect(StatusItemClick((type, [])) == .panel)
    }

    @Test("No event at all is the panel's")
    func none() {
        #expect(StatusItemClick(nil) == .panel)
    }

    @Test("ODD: any event with Control down is the menu's, and not a click alone", arguments: [NSEvent.EventType.keyDown, .mouseMoved])
    func controlWithNoClick(type: NSEvent.EventType) {
        #expect(StatusItemClick((type, .control)) == .menu)
    }
}
