import Foundation
import Security

/// Whether this program may ask macOS about Accessibility at all.
///
/// macOS keeps the person's switch under a bundle identifier and pins it to the signature of the program that first
/// asked under that identifier. A program that carries the release's identifier and is not the signed release, such
/// as an unsigned Release build, pins the switch named QotaFolio to itself: the switch then shows on, and the signed
/// app is refused. That happened on 11 December. So a program that claims the release's identifier asks only when
/// its own code satisfies the release's requirement. Every other program asks under an identifier of its own, which
/// pins no switch of the release: a Debug build is `net.c2coast.QotaFolio.dev`, a lane has its own, and a tool with no
/// bundle identifier asks under its terminal's.
public nonisolated struct Asker: Equatable, Sendable {
    /// The identifier the shipping app is signed under, as `AppIdentity.productionBundleID` says.
    public static let releaseIdentifier = "net.c2coast.QotaFolio"

    /// The release's designated requirement, as macOS recorded it for the signed app in its privacy database on
    /// 11 December: Developer ID, the team NCCKY76LD4, and the release's identifier. An unsigned build, which macOS
    /// knows by its code hash alone, does not satisfy it, and neither does a build signed for development.
    public static let releaseRequirement = """
        anchor apple generic and identifier "net.c2coast.QotaFolio" and (certificate leaf[field.1.2.840.113635.100.6.1.9] \
        or certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13] \
        and certificate leaf[subject.OU] = NCCKY76LD4)
        """

    /// The bundle identifier the program declares. A bare binary's is the one its own Info.plist section declares.
    public let bundleID: String?
    /// Whether the program's own code satisfies `releaseRequirement`.
    public let isSignedRelease: Bool

    public init(bundleID: String?, isSignedRelease: Bool) {
        self.bundleID = bundleID
        self.isSignedRelease = isSignedRelease
    }

    /// Whether the program may ask. Only a program that claims the release's identifier is ever refused.
    public var mayAsk: Bool {
        isSignedRelease || bundleID != Self.releaseIdentifier
    }

    /// This program, read once.
    static let this: Asker = {
        var code: SecCode?
        let signed = SecCodeCopySelf([], &code) == errSecSuccess && code.map(satisfiesRelease) == true
        return Asker(bundleID: Bundle.main.bundleIdentifier, isSignedRelease: signed)
    }()

    /// Whether a running program's code satisfies the release's requirement.
    public static func satisfiesRelease(_ code: SecCode) -> Bool {
        guard let requirement = requirement() else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    /// Whether a program on disk satisfies the release's requirement.
    public static func satisfiesRelease(_ code: SecStaticCode) -> Bool {
        guard let requirement = requirement() else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private static func requirement() -> SecRequirement? {
        var requirement: SecRequirement?
        return SecRequirementCreateWithString(releaseRequirement as CFString, [], &requirement) == errSecSuccess ? requirement : nil
    }
}
