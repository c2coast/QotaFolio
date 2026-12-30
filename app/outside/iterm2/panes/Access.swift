import ApplicationServices
import Foundation

/// Whether this process may read other apps through Accessibility, and the call that asks the person.
///
/// Reading needs the person's switch in System Settings and no entitlement and no key in `Info.plist`: the app
/// runs outside the App Sandbox, which refuses the API whatever the entitlements, and the hardened runtime has no
/// exception for it. A test process has no permission, so nothing here runs in a test.
///
/// A program that `Asker` refuses never asks: it is not allowed, and the question never comes up. So no unsigned
/// build under the release's identifier pins the person's switch to itself.
public nonisolated enum PaneAccess {
    /// Whether the app may read iTerm2's accessibility tree now. It never shows anything, so a caller may ask it as
    /// often as it likes.
    public static var isAllowed: Bool {
        #if DEBUG
        if let held { return held }
        #endif
        return Asker.this.mayAsk && AXIsProcessTrusted()
    }

    #if DEBUG
    /// The answer `isAllowed` gives in macOS's place, or none. Only `tools/views` sets it, once, before it draws: macOS
    /// answers for the terminal that ran the tool, and a picture of the app must not depend on it.
    nonisolated(unsafe) public static var held: Bool?
    #endif

    /// Whether this program may ask at all: no for a program under the release's identifier that is not the signed
    /// release, which `Asker` refuses, so that it is never allowed whatever the person's switch says.
    public static var mayAsk: Bool {
        Asker.this.mayAsk
    }

    /// Brings up the system's own question, which names the app and opens System Settings at its pane. Nothing
    /// calls it by itself: a button in Settings does. It answers whether the app may read now, which is usually no
    /// until the person has turned the switch on.
    @discardableResult
    public static func ask() -> Bool {
        guard Asker.this.mayAsk else { return false }
        // The key is the value of kAXTrustedCheckOptionPrompt, written out because the constant is a mutable global.
        return AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }
}
