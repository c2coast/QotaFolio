import ClaudeCode
import Foundation
import Kit
import Testing

/// The plan, step by step, from grounds written by hand.
struct ClaudeCodePlanTests {
    let here = "/Applications/QotaFolio.app"
    let there = "/Users/someone/Downloads/QotaFolio.app"

    func ground(_ found: ClaudeCodeLink.Found, claudeCode: Bool = true, readOnly: Bool = false) -> ClaudeCodeLink.Ground {
        ClaudeCodeLink.Ground(app: here, claudeCode: claudeCode, found: found, readOnly: readOnly)
    }

    @Test func `a press with nothing there makes the link`() {
        #expect(ClaudeCodeLink.plan(.connect, on: ground(.nothing)) == .make)
    }

    @Test func `a press with no Claude Code makes nothing`() {
        #expect(ClaudeCodeLink.plan(.connect, on: ground(.nothing, claudeCode: false)) == .leave)
    }

    @Test func `a press or a launch points a link of ours to another copy at this one`() {
        #expect(ClaudeCodeLink.plan(.connect, on: ground(.ours(app: there))) == .pointAgain)
        #expect(ClaudeCodeLink.plan(.keep, on: ground(.ours(app: there))) == .pointAgain)
    }

    @Test func `a launch makes no link where there is none`() {
        #expect(ClaudeCodeLink.plan(.keep, on: ground(.nothing)) == .leave)
    }

    @Test func `a link already right is left`() {
        #expect(ClaudeCodeLink.plan(.connect, on: ground(.ours(app: here))) == .leave)
        #expect(ClaudeCodeLink.plan(.keep, on: ground(.ours(app: here))) == .leave)
    }

    @Test func `what is not ours is left by every intent`() {
        for intent in [ClaudeCodeLink.Intent.connect, .keep, .remove] {
            #expect(ClaudeCodeLink.plan(intent, on: ground(.notOurs)) == .leave)
        }
    }

    @Test func `an app on a read-only volume makes and points no link`() {
        #expect(ClaudeCodeLink.plan(.connect, on: ground(.nothing, readOnly: true)) == .leave)
        #expect(ClaudeCodeLink.plan(.keep, on: ground(.ours(app: there), readOnly: true)) == .leave)
    }

    @Test func `uninstall removes a link of ours wherever it points`() {
        #expect(ClaudeCodeLink.plan(.remove, on: ground(.ours(app: here))) == .remove)
        #expect(ClaudeCodeLink.plan(.remove, on: ground(.ours(app: there), readOnly: true)) == .remove)
        #expect(ClaudeCodeLink.plan(.remove, on: ground(.nothing)) == .leave)
    }

    @Test func `the connection says each case`() {
        #expect(ClaudeCodeLink.connection(on: ground(.nothing)) == .notConnected)
        #expect(ClaudeCodeLink.connection(on: ground(.nothing, claudeCode: false)) == .noClaudeCode)
        #expect(ClaudeCodeLink.connection(on: ground(.ours(app: here))) == .connected)
        #expect(ClaudeCodeLink.connection(on: ground(.ours(app: there))) == .elsewhere(there))
        #expect(ClaudeCodeLink.connection(on: ground(.notOurs)) == .taken)
    }

    @Test func `an app on a read-only volume says it cannot connect, where a press would do nothing`() {
        #expect(ClaudeCodeLink.connection(on: ground(.nothing, readOnly: true)) == .readOnly)
        #expect(ClaudeCodeLink.connection(on: ground(.ours(app: there), readOnly: true)) == .readOnly)
        #expect(ClaudeCodeLink.connection(on: ground(.nothing, claudeCode: false, readOnly: true)) == .noClaudeCode)
        #expect(ClaudeCodeLink.connection(on: ground(.notOurs, readOnly: true)) == .taken)
    }
}

/// The doing, on a home folder of the test's own, with an app the test lays out beside it.
struct ClaudeCodeLinkTests {
    let home: URL
    let app: URL

    init() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ClaudeCodeLinkTests-\(UUID().uuidString)")
        home = root.appending(path: "home")
        app = root.appending(path: "Applications/QotaFolio.app")
        try FileManager.default.createDirectory(at: home.appending(path: ".claude"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app.appending(path: "Contents/Resources/Plugin"), withIntermediateDirectories: true)
    }

    var link: URL { home.appending(path: ".claude/skills/qotafolio") }
    var plugin: String { app.appending(path: "Contents/Resources/Plugin").path }

    func destination() throws -> String { try FileManager.default.destinationOfSymbolicLink(atPath: link.path) }

    func linkTo(_ destination: String) throws {
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: destination)
    }

    @Test func `a press makes the link and the skills folder, and the app is connected`() throws {
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .notConnected)
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .made)
        #expect(try destination() == plugin)
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .connected)
        #expect(try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path) == ["qotafolio"])
    }

    @Test func `a press twice makes the link once`() throws {
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .made)
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .left)
        #expect(try destination() == plugin)
    }

    @Test func `with no Claude Code folder a press makes nothing`() throws {
        try FileManager.default.removeItem(at: home.appending(path: ".claude"))
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .noClaudeCode)
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .left)
        #expect(!FileManager.default.fileExists(atPath: home.appending(path: ".claude").path))
    }

    @Test func `a launch points a link of ours to a copy that is gone at this app`() throws {
        try linkTo("/Users/someone/Downloads/QotaFolio 2.app/Contents/Resources/Plugin")
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .elsewhere("/Users/someone/Downloads/QotaFolio 2.app"))
        #expect(ClaudeCodeLink.apply(.keep, app: app, home: home) == .pointedAgain)
        #expect(try destination() == plugin)
        #expect(try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path) == ["qotafolio"])
    }

    @Test func `a relative link of ours is read against its folder`() throws {
        try linkTo("../../../Applications/QotaFolio.app/Contents/Resources/Plugin")
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .connected)
        try FileManager.default.removeItem(at: link)
        try linkTo("../../Applications/QotaFolio.app/Contents/Resources/Plugin")
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .elsewhere(home.standardizedFileURL.path + "/Applications/QotaFolio.app"))
    }

    @Test func `a launch makes no link where there is none`() throws {
        #expect(ClaudeCodeLink.apply(.keep, app: app, home: home) == .left)
        #expect(!FileManager.default.fileExists(atPath: link.deletingLastPathComponent().path))
    }

    @Test func `a link to something else and a folder are taken, and stay`() throws {
        try linkTo("/opt/plugins/qotafolio")
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .taken)
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .left)
        #expect(ClaudeCodeLink.apply(.remove, app: app, home: home) == .left)
        #expect(try destination() == "/opt/plugins/qotafolio")

        try FileManager.default.removeItem(at: link)
        try FileManager.default.createDirectory(at: link, withIntermediateDirectories: true)
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .taken)
        #expect(ClaudeCodeLink.apply(.connect, app: app, home: home) == .left)
        #expect(ClaudeCodeLink.apply(.remove, app: app, home: home) == .left)
        var folder: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: link.path, isDirectory: &folder) && folder.boolValue)
    }

    @Test func `uninstall removes a link of ours, and leaves the skills folder`() throws {
        try linkTo("/Users/someone/Downloads/QotaFolio.app/Contents/Resources/Plugin")
        #expect(ClaudeCodeLink.apply(.remove, app: app, home: home) == .removed)
        #expect(try FileManager.default.contentsOfDirectory(atPath: link.deletingLastPathComponent().path) == [])
        #expect(ClaudeCodeLink.connection(app: app, home: home) == .notConnected)
    }

    @Test func `the data folder goes when it is empty, and stays when it holds a file`() throws {
        let data = home.appending(path: ".claude/plugins/data/qotafolio-skills-dir")
        #expect(ClaudeCodeLink.removeData(home: home))
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        #expect(ClaudeCodeLink.removeData(home: home))
        #expect(!FileManager.default.fileExists(atPath: data.path))
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        try Data("another program's".utf8).write(to: data.appending(path: "note"))
        #expect(ClaudeCodeLink.removeData(home: home))
        #expect(FileManager.default.fileExists(atPath: data.appending(path: "note").path))
    }
}
