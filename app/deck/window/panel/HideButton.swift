// The Deck's hide button, as it looks and as VoiceOver reads it: a round grey button with a cross. It takes no mouse
// event. The grip holds it, puts it in its zone's square, shows it while the pointer is over the Deck, and hears the
// press.
import AppKit
import DeckHost
import Foundation
import Kit

@MainActor
final class HideButton: NSView {
    /// What a person reads in the button's tooltip, and what VoiceOver says of it.
    static let words = "Hide the Deck for this session. Type /deck there to bring it back."

    /// What VoiceOver's press does. A pointer's press comes through the grip.
    var press: (() -> Void)?
    var look = Look() { didSet { needsDisplay = true } }
    /// Whether the mouse holds the button down.
    var isPressed = false { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let dark = look.scheme == .dark
        let colour = { [look] (colour: Looks<Colour>) in NSColor(colour(dark: dark, increased: look.moreContrast), dark: dark) }
        colour(isPressed ? Tokens.DeckWindow.hideDiscPressed : Tokens.DeckWindow.hideDisc).setFill()
        NSBezierPath(ovalIn: bounds).fill()
        let shape = NSImage.SymbolConfiguration(pointSize: Tokens.DeckWindow.hideCross, weight: .bold)
            .applying(.init(paletteColors: [colour(Tokens.DeckWindow.hideCrossInk)]))
        guard let cross = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?.withSymbolConfiguration(shape) else { return }
        cross.draw(in: CGRect(x: bounds.midX - cross.size.width / 2, y: bounds.midY - cross.size.height / 2, width: cross.size.width, height: cross.size.height))
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { Self.words }
    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}

extension NSColor {
    /// A design value's colour, in a light or a dark look.
    convenience init(_ colour: Colour, dark: Bool) {
        let parts = colour.parts(dark: dark)
        self.init(srgbRed: parts.red, green: parts.green, blue: parts.blue, alpha: parts.alpha)
    }
}
