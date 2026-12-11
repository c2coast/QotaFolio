import Foundation

/// Where in System Settings a person allows the app to read other apps, for the macOS that runs it: the name of
/// the pane, and the address that opens it. The table is pure. The app opens the address through `BrowserOpening`.
///
/// What each row stands on:
/// - Before macOS 27 the pane is "Accessibility", under Privacy & Security.
/// - On macOS 27.0 to 27.2 it is "Device Control and Data Access". The string is in this Mac's
///   SecurityPrivacyExtension on 27.2.1, which still carries the anchor `Privacy_Accessibility`.
/// - From macOS 27.3 Apple's release notes split it into "System & App Protection Override" and "Accessibility".
///   Which of the two holds a program that only reads another app's windows is not stated, so the row names both.
///   The anchor of the new panes was not read, so the old one stands until it is.
public nonisolated struct AccessSettings: Equatable, Sendable {
    /// The names a person may find the switch under, the likeliest first. One name before macOS 27.3.
    public let paneNames: [String]
    /// The address that opens System Settings at the pane.
    public let address: URL

    public init(paneNames: [String], address: URL) {
        self.paneNames = paneNames
        self.address = address
    }

    /// The row for a macOS version.
    public static func forSystem(_ version: OperatingSystemVersion) -> AccessSettings {
        let names: [String]
        switch (version.majorVersion, version.minorVersion) {
        case (..<27, _):
            names = ["Accessibility"]
        case (27, ..<3):
            names = ["Device Control and Data Access"]
        default:
            names = ["System & App Protection Override", "Accessibility"]
        }
        return AccessSettings(paneNames: names, address: address)
    }

    /// The row for the Mac that runs the app.
    public static var current: AccessSettings {
        forSystem(ProcessInfo.processInfo.operatingSystemVersion)
    }

    private static let address = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
}
