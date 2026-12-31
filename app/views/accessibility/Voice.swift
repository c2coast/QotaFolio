import SwiftUI

/// How `AccessibilityAnnouncer` reaches the person's VoiceOver: each a function that `tools/signin-places` replaces, so that
/// it reads what the app says and nobody hears it. The views decide when each is called and with which words.
@MainActor struct Voice {
    /// Says a sentence.
    var announce: (String) -> Void
    /// Says that the elements of the screen are new.
    var layoutChanged: () -> Void
    /// Says that the whole screen is new.
    var screenChanged: () -> Void

    static var live: Voice {
        Voice(
            announce: { AccessibilityNotification.Announcement($0).post() },
            layoutChanged: { AccessibilityNotification.LayoutChanged().post() },
            screenChanged: { AccessibilityNotification.ScreenChanged().post() })
    }
}
