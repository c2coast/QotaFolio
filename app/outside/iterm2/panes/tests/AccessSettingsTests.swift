import Foundation
@testable import Panes
import Testing

/// The pane's name for each macOS the product runs on, from what was read in System Settings on 27.2.1 and from
/// Apple's notes for the rest.
@Suite("Where a person allows the app")
struct AccessSettingsTests {
    static func version(_ major: Int, _ minor: Int, _ patch: Int = 0) -> OperatingSystemVersion {
        OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
    }

    @Test("before macOS 27 the pane is Accessibility")
    func before27() {
        #expect(AccessSettings.forSystem(Self.version(26, 5)).paneNames == ["Accessibility"])
        #expect(AccessSettings.forSystem(Self.version(15, 6)).paneNames == ["Accessibility"])
    }

    @Test("on macOS 27.0 to 27.2 the pane is Device Control and Data Access")
    func deviceControl() {
        for (minor, patch) in [(0, 0), (0, 1), (1, 0), (2, 0), (2, 1)] {
            #expect(AccessSettings.forSystem(Self.version(27, minor, patch)).paneNames == ["Device Control and Data Access"])
        }
    }

    @Test("from macOS 27.3 the row names both panes of the split")
    func split() {
        #expect(AccessSettings.forSystem(Self.version(27, 3)).paneNames == ["System & App Protection Override", "Accessibility"])
        #expect(AccessSettings.forSystem(Self.version(28, 0)).paneNames == ["System & App Protection Override", "Accessibility"])
    }

    @Test("the address opens Privacy and Security at its Accessibility anchor")
    func address() {
        #expect(AccessSettings.forSystem(Self.version(27, 2)).address.absoluteString
            == "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }
}
