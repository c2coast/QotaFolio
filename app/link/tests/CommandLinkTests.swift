import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// The link on a home folder of the test's own, to an app the test lays out beside it.
struct CommandLinkTests {
    let home: URL
    let app: URL
    let release = AppIdentity(bundleID: AppIdentity.productionBundleID)

    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "CommandLinkTests-\(UUID().uuidString)")
        home = root.appending(path: "home")
        app = root.appending(path: "Applications/QotaFolio.app")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        try Data().write(to: qota(of: app))
    }

    var link: URL { CommandLink.link(home: home) }

    func qota(of app: URL) -> URL { app.appending(path: "Contents/MacOS/qota") }

    func destination() throws -> String { try FileManager.default.destinationOfSymbolicLink(atPath: link.path) }

    func ourLink(to destination: String) throws {
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: destination)
    }

    func binHoldsOnlyTheLink() throws -> Bool {
        try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path) == ["qota"]
    }

    @Test func `with nothing there, the link is made, with its folder`() throws {
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .made)
        #expect(try destination() == qota(of: app).path)
        #expect(try binHoldsOnlyTheLink())
    }

    @Test func `a link of ours to an older place is pointed at this app`() throws {
        try ourLink(to: "/Users/someone/Downloads/QotaFolio.app/Contents/MacOS/qota")
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .repointed)
        #expect(try destination() == qota(of: app).path)
        #expect(try binHoldsOnlyTheLink())
    }

    @Test func `a link of ours relative to its folder, to an app that is gone, is pointed at this app`() throws {
        try ourLink(to: "../../Gone/QotaFolio 2.app/Contents/MacOS/qota")
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .repointed)
        #expect(try destination() == qota(of: app).path)
    }

    @Test func `a link already right is left untouched`() throws {
        try ourLink(to: qota(of: app).path)
        let before = try FileManager.default.attributesOfItem(atPath: link.path)[.systemFileNumber] as? Int
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .alreadyRight)
        #expect(try FileManager.default.attributesOfItem(atPath: link.path)[.systemFileNumber] as? Int == before)
    }

    @Test func `a regular file in the place stays as it is`() throws {
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho mine\n".utf8).write(to: link)
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .notOurs)
        #expect(try Data(contentsOf: link) == Data("#!/bin/sh\necho mine\n".utf8))
    }

    @Test(arguments: ["/opt/homebrew/bin/qota", "/Applications/Other.app/Contents/MacOS/other", "../lib/qota"])
    func `a link to something that is not an app's qota stays as it is`(stranger: String) throws {
        try ourLink(to: stranger)
        #expect(CommandLink.keep(app: app, identity: release, home: home) == .notOurs)
        #expect(try destination() == stranger)
    }

    @Test(arguments: ["net.c2coast.QotaFolio.dev", "net.c2coast.QotaFolio.dev.verify"])
    func `an identity that is not the release keeps no link, and touches none`(bundleID: String) throws {
        let identity = AppIdentity(bundleID: bundleID)
        #expect(CommandLink.keep(app: app, identity: identity, home: home) == .notRelease)
        #expect(!FileManager.default.fileExists(atPath: link.deletingLastPathComponent().path))
        try ourLink(to: "/Applications/QotaFolio.app/Contents/MacOS/qota")
        #expect(CommandLink.keep(app: app, identity: identity, home: home) == .notRelease)
        #expect(try destination() == "/Applications/QotaFolio.app/Contents/MacOS/qota")
    }

    /// Gatekeeper runs a quarantined download that was never moved from a randomized read-only mount. The
    /// Mac's sealed system volume is a read-only volume every Mac has, so the test runs on it.
    @Test func `an app on a read-only volume keeps no link, and touches none`() throws {
        let readOnly = URL(filePath: "/System/Applications/Calculator.app")
        #expect(CommandLink.keep(app: readOnly, identity: release, home: home) == .readOnlyVolume)
        #expect(!FileManager.default.fileExists(atPath: link.deletingLastPathComponent().path))
        try ourLink(to: qota(of: app).path)
        #expect(CommandLink.keep(app: readOnly, identity: release, home: home) == .readOnlyVolume)
        #expect(try destination() == qota(of: app).path)
    }

    @Test func `two launches at once end in the one link`() async throws {
        try ourLink(to: "/Old/QotaFolio.app/Contents/MacOS/qota")
        let (app, home, release) = (app, home, release)
        let kept = await withTaskGroup(of: CommandLink.Kept.self) { group in
            for _ in 0..<16 {
                group.addTask { CommandLink.keep(app: app, identity: release, home: home) }
            }
            return await group.reduce(into: [CommandLink.Kept]()) { $0.append($1) }
        }
        #expect(kept.allSatisfy { [.repointed, .alreadyRight].contains($0) })
        #expect(try destination() == qota(of: app).path)
        #expect(try binHoldsOnlyTheLink())
    }

    @Test func `two first launches at once make the one link, and neither overwrites the other`() async throws {
        let (app, home, release) = (app, home, release)
        let kept = await withTaskGroup(of: CommandLink.Kept.self) { group in
            for _ in 0..<16 {
                group.addTask { CommandLink.keep(app: app, identity: release, home: home) }
            }
            return await group.reduce(into: [CommandLink.Kept]()) { $0.append($1) }
        }
        #expect(kept.filter { $0 == .made }.count == 1)
        #expect(kept.allSatisfy { [.made, .alreadyRight].contains($0) })
        #expect(try destination() == qota(of: app).path)
        #expect(try binHoldsOnlyTheLink())
    }

    @Test(arguments: ["/Applications/QotaFolio.app/Contents/MacOS/qota", "../../Gone/QotaFolio 2.app/Contents/MacOS/qota"])
    func `Uninstall removes a link of ours, and leaves its folders`(ours: String) throws {
        try ourLink(to: ours)
        #expect(CommandLink.remove(identity: release, home: home))
        #expect((try? destination()) == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path).isEmpty)
    }

    @Test func `Uninstall with no link there has nothing to do, and makes no folder`() {
        #expect(CommandLink.remove(identity: release, home: home))
        #expect(!FileManager.default.fileExists(atPath: link.deletingLastPathComponent().path))
    }

    @Test(arguments: ["/opt/homebrew/bin/qota", "/Applications/Other.app/Contents/MacOS/other", "../lib/qota"])
    func `Uninstall leaves a link that is not ours`(stranger: String) throws {
        try ourLink(to: stranger)
        #expect(CommandLink.remove(identity: release, home: home))
        #expect(try destination() == stranger)
    }

    @Test func `Uninstall leaves a file or a folder in the place`() throws {
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho mine\n".utf8).write(to: link)
        #expect(CommandLink.remove(identity: release, home: home))
        #expect(try Data(contentsOf: link) == Data("#!/bin/sh\necho mine\n".utf8))
        try FileManager.default.removeItem(at: link)
        try FileManager.default.createDirectory(at: link, withIntermediateDirectories: false)
        #expect(CommandLink.remove(identity: release, home: home))
        #expect(try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path) == ["qota"])
    }

    @Test(arguments: ["net.c2coast.QotaFolio.dev", "net.c2coast.QotaFolio.dev.verify"])
    func `Uninstall of an identity that is not the release leaves the release's link`(bundleID: String) throws {
        try ourLink(to: "/Applications/QotaFolio.app/Contents/MacOS/qota")
        #expect(CommandLink.remove(identity: AppIdentity(bundleID: bundleID), home: home))
        #expect(try destination() == "/Applications/QotaFolio.app/Contents/MacOS/qota")
    }
}
