import AppKit

/// What a click on the batteries asks for, by the event that QotaFolio handled last when their button acts. The button acts as the
/// left or the right button of the mouse is let go on it, and when something presses it for the person, such as VoiceOver.
///
/// An event with Control down asks for the menu whatever it is, a key too. `StatusItemClickTests` holds that as it is today.
nonisolated enum StatusItemClick: Equatable, Sendable {
    /// The panel opens, or goes when it is open.
    case panel
    /// The batteries' own menu opens.
    case menu

    /// Takes the event, or nil where there is none.
    init(_ event: (type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags)?) {
        guard let event else { self = .panel; return }
        self = event.type == .rightMouseUp || event.modifiers.contains(.control) ? .menu : .panel
    }
}
