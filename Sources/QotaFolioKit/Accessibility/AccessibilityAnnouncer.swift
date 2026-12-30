import SwiftUI

@MainActor public enum AccessibilityAnnouncer {
    /// The person's VoiceOver. A bench puts its own here before it draws anything, and the app never sets it.
    static var voice = Voice.live

    public static func announce(_ message: String) {
        voice.announce(message)
    }

    public static func layoutChanged() {
        voice.layoutChanged()
    }

    public static func screenChanged() {
        voice.screenChanged()
    }
}
