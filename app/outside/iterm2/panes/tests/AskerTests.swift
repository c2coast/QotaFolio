import Foundation
@testable import Panes
import Security
import Testing

/// Which program may ask macOS about Accessibility. On 11 December the switch named QotaFolio was pinned to an
/// unsigned build that carried the release's identifier, so the signed app was refused while the switch showed on.
/// These cases are worked by hand from that entry and from how each build is signed.
@Suite("Which program may ask macOS about Accessibility")
struct AskerTests {
    @Test("an unsigned build under the release's identifier never asks")
    func anUnsignedReleaseNeverAsks() {
        #expect(!Asker(bundleID: "net.c2coast.QotaFolio", isSignedRelease: false).mayAsk)
    }

    @Test("the signed release asks")
    func theSignedReleaseAsks() {
        #expect(Asker(bundleID: "net.c2coast.QotaFolio", isSignedRelease: true).mayAsk)
    }

    @Test("a Debug build, a lane and a tool ask under identifiers of their own")
    func othersAskUnderTheirOwn() {
        #expect(Asker(bundleID: "net.c2coast.QotaFolio.dev", isSignedRelease: false).mayAsk)
        #expect(Asker(bundleID: "net.c2coast.QotaFolio.dev.verify", isSignedRelease: false).mayAsk)
        #expect(Asker(bundleID: "panes-tool", isSignedRelease: false).mayAsk)
        #expect(Asker(bundleID: nil, isSignedRelease: false).mayAsk)
    }

    /// A requirement that does not parse would refuse the signed release too.
    @Test("the release's requirement is one that macOS reads")
    func theRequirementParses() {
        var requirement: SecRequirement?
        #expect(SecRequirementCreateWithString(Asker.releaseRequirement as CFString, [], &requirement) == errSecSuccess)
        #expect(requirement != nil)
    }

    /// make test builds with CODE_SIGNING_ALLOWED=NO, so this bundle carries at most the linker's signature, which
    /// names no certificate: the kind of build that pinned the switch. The requirement is read with this binary's own
    /// identifier in place of the release's, so that only its signature can refuse it: a requirement weakened to the
    /// identifier alone would let it pass.
    @Test("an unsigned build does not satisfy the release's requirement")
    func anUnsignedBuildIsNotTheRelease() throws {
        let bundle = try #require(Bundle.allBundles.first { $0.bundleURL.lastPathComponent == "PanesTests.xctest" })
        // The linker signs a binary under its file's name and seals no resources, so none are checked: 1 << 2 is
        // kSecCSDoNotValidateResources, which this module may not name.
        let own = try #require(bundle.executableURL?.lastPathComponent)
        let text = Asker.releaseRequirement.replacingOccurrences(of: #"identifier "\#(Asker.releaseIdentifier)""#, with: #"identifier "\#(own)""#)
        #expect(text != Asker.releaseRequirement)
        var requirement: SecRequirement?
        #expect(SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess)
        var code: SecStaticCode?
        #expect(SecStaticCodeCreateWithPath(bundle.bundleURL as CFURL, [], &code) == errSecSuccess)
        let unsigned = try #require(code)
        let ownRelease = try #require(requirement)
        #expect(SecStaticCodeCheckValidity(unsigned, SecCSFlags(rawValue: 1 << 2), ownRelease) != errSecSuccess)
    }
}
