import ClaudeCode
import Foundation
@testable import QotaFolioKit
import QotaFolioModel
import Testing

/// Uninstall's table against a home folder of the test's own, with every place in it made. The three calls that
/// reach the system's services are stand-ins that say what they were asked.
struct UninstallPlacesTests {
    let root: URL
    let home: URL
    let app: URL
    let trashFolder: URL
    let release = AppIdentity(bundleID: AppIdentity.productionBundleID)
    let asked = StandInCalls()

    init() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "UninstallPlacesTests-\(UUID().uuidString)")
        home = root.appending(path: "home")
        app = root.appending(path: "Applications/QotaFolio.app")
        trashFolder = root.appending(path: "Trash")
        for folder in [home, app.appending(path: "Contents/MacOS"), app.appending(path: "Contents/Resources/Plugin"), trashFolder] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data().write(to: app.appending(path: "Contents/MacOS/qota"))
    }

    func mac(claudeHome: URL?, trashes: Bool = true) -> UninstallPlaces.Mac {
        let (asked, trashFolder) = (asked, trashFolder)
        return UninstallPlaces.Mac(
            identity: release, home: home, claudeHome: claudeHome, app: app,
            removeDomain: { domain in asked.say("domain \(domain)") },
            resetAccess: { id in
                asked.say("access \(id)")
                return true
            },
            trash: { bundle in
                asked.say("trash \(bundle.lastPathComponent)")
                return trashes && (try? FileManager.default.moveItem(at: bundle, to: trashFolder.appending(path: bundle.lastPathComponent))) != nil
            }
        )
    }

    /// Every place the table names, made as the app, Claude Code and macOS make them.
    func makeEveryPlace(_ places: [UninstallPlace]) throws {
        for place in places {
            switch place.kind {
            case .files:
                for path in place.paths {
                    try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data("kept".utf8).write(to: path)
                }
            case .commandLink:
                try link(place.paths[0], to: app.appending(path: "Contents/MacOS/qota").path)
            case .claudeCodeLink:
                try link(place.paths[0], to: app.appending(path: "Contents/Resources/Plugin").path)
            case .claudeCodeData:
                try FileManager.default.createDirectory(at: place.paths[0], withIntermediateDirectories: true)
            case .preferences, .accessibility, .app:
                break
            }
        }
    }

    func link(_ path: URL, to destination: String) throws {
        try FileManager.default.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: path.path, withDestinationPath: destination)
    }

    func isThere(_ path: URL) -> Bool {
        (try? FileManager.default.attributesOfItem(atPath: path.path)) != nil
    }

    @Test func `the table names each place once, in the order it runs`() {
        #expect(UninstallPlaces.all(on: mac(claudeHome: home)).map(\.kind) == UninstallPlace.Kind.allCases)
    }

    @Test func `with every place made, every place goes`() throws {
        let places = UninstallPlaces.all(on: mac(claudeHome: home))
        try makeEveryPlace(places)
        #expect(places.flatMap(\.paths).allSatisfy(isThere))

        let left = places.filter { !$0.remove() }.map(\.kind)

        #expect(left == [])
        #expect(places.flatMap(\.paths).filter(isThere) == [])
        #expect(isThere(trashFolder.appending(path: "QotaFolio.app")))
        #expect(asked.said == ["domain \(release.preferencesDomain)", "access \(release.bundleID)", "trash QotaFolio.app"])
        // The folders other programs share stay.
        #expect(isThere(home.appending(path: ".local/bin")))
        #expect(isThere(home.appending(path: ".claude/skills")))
        #expect(isThere(home.appending(path: ".claude/plugins/data")))
    }

    @Test func `with nothing made, every place goes, and nothing is a failure`() {
        let places = UninstallPlaces.all(on: mac(claudeHome: home))
        #expect(places.filter { $0.kind != .app && !$0.remove() }.map(\.kind) == [])
    }

    @Test func `what is not QotaFolio's stays, and is no failure`() throws {
        let places = UninstallPlaces.all(on: mac(claudeHome: home))
        let skill = ClaudeCodeLink.link(home: home)
        try link(skill, to: "/opt/plugins/qotafolio")
        let note = ClaudeCodeLink.data(home: home).appending(path: "note")
        try FileManager.default.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("another program's".utf8).write(to: note)

        #expect(places.filter { [.claudeCodeLink, .claudeCodeData].contains($0.kind) && !$0.remove() }.map(\.kind) == [])
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: skill.path) == "/opt/plugins/qotafolio")
        #expect(isThere(note))
    }

    @Test func `a build that connected no Claude Code has no Claude Code places`() throws {
        let places = UninstallPlaces.all(on: mac(claudeHome: nil))
        let ours = places.filter { [.claudeCodeLink, .claudeCodeData].contains($0.kind) }
        #expect(ours.allSatisfy { $0.paths.isEmpty && $0.remove() })
    }

    @Test func `an app that would not go to the Trash is what the table says is left`() {
        let places = UninstallPlaces.all(on: mac(claudeHome: home, trashes: false))
        #expect(places.filter { !$0.remove() }.map(\.kind) == [.app])
        #expect(isThere(app))
    }
}

/// What the stand-ins were asked, in order.
final class StandInCalls: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func say(_ line: String) { lock.withLock { lines.append(line) } }
    var said: [String] { lock.withLock { lines } }
}
