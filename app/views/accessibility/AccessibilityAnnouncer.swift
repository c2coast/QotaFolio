/// What the app says to a person who uses VoiceOver. Every sentence that the app speaks goes through here.
@MainActor enum AccessibilityAnnouncer {
    /// The person's VoiceOver. `tools/signin-places` puts its own here before it draws anything, and the app never sets it.
    static var voice = Voice.live

    static func announce(_ message: String) {
        voice.announce(message)
    }

    static func layoutChanged() {
        voice.layoutChanged()
    }

    static func screenChanged() {
        voice.screenChanged()
    }
}
