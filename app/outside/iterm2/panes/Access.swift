import ApplicationServices
import Foundation

/// Whether this process may read other apps through Accessibility, and the call that asks the person.
///
/// Reading needs the person's switch in System Settings and no entitlement and no key in `Info.plist`: the app
/// runs outside the App Sandbox, which refuses the API whatever the entitlements, and the hardened runtime has no
/// exception for it. A test process has no permission, so nothing here runs in a test.
public nonisolated enum PaneAccess {
    /// Whether the app may read iTerm2's accessibility tree now. It never shows anything, so a caller may ask it as
    /// often as it likes.
    public static var isAllowed: Bool {
        AXIsProcessTrusted()
    }

    /// Brings up the system's own question, which names the app and opens System Settings at its pane. Nothing
    /// calls it by itself: a button in Settings does. It answers whether the app may read now, which is usually no
    /// until the person has turned the switch on.
    @discardableResult
    public static func ask() -> Bool {
        // The key is the value of kAXTrustedCheckOptionPrompt, written out because the constant is a mutable global.
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}
