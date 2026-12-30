import Foundation
import Kit
import QotaFolioKit
import Testing

/// The names the release owns, written out by hand from version 1.0.0, and the development build's apart
/// from every one of them.
struct AppIdentityTests {
    let release = AppIdentity(bundleID: "net.c2coast.QotaFolio")
    let development = AppIdentity(bundleID: "net.c2coast.QotaFolio.dev")
    let home = URL(filePath: "/home-of-a-test", directoryHint: .isDirectory)

    @Test("The release keeps the Keychain service, the group and the domain that version 1.0.0 used")
    func theReleaseKeepsTheNamesOfVersionOne() {
        #expect(release.keychainService == "net.c2coast.QotaFolio.oauth-token-set")
        #expect(release.appGroupIdentifier == "NCCKY76LD4.group.net.c2coast.QotaFolio")
        #expect(release.preferencesDomain == "net.c2coast.QotaFolio")
        #expect(release.statusItemAutosaveName == "net.c2coast.QotaFolio.status-item")
    }

    @Test("The release's lease and store are in its support folder, 1.0.0's settings and the older files in its container, and its files in the group")
    func theReleaseFindsItsFilesUnderTheHomeFolder() {
        #expect(release.leaseFile(home: home).path
            == "/home-of-a-test/Library/Application Support/net.c2coast.QotaFolio/single-instance.lock")
        #expect(release.historyStore(home: home).path
            == "/home-of-a-test/Library/Application Support/net.c2coast.QotaFolio/history.sqlite")
        #expect(release.legacyPreferencesFile(home: home).path
            == "/home-of-a-test/Library/Containers/net.c2coast.QotaFolio/Data/Library/Preferences/net.c2coast.QotaFolio.plist")
        #expect(release.legacySandboxFolder(home: home).path
            == "/home-of-a-test/Library/Containers/net.c2coast.QotaFolio/Data/Library/Application Support/net.c2coast.QotaFolio")
        #expect(release.legacyFilesFolder(home: home).path
            == "/home-of-a-test/Library/Group Containers/NCCKY76LD4.group.net.c2coast.QotaFolio/Library/Application Support/QotaFolio")
    }

    @Test("The hub's socket is in the support folder, and a lane's has its own")
    func theHubsSocketIsInTheSupportFolder() {
        #expect(release.hubSocket(home: home).path
            == "/home-of-a-test/Library/Application Support/net.c2coast.QotaFolio/hub.sock")
        #expect(AppIdentity(bundleID: "net.c2coast.QotaFolio.dev.verify").hubSocket(home: home).path
            == "/home-of-a-test/Library/Application Support/net.c2coast.QotaFolio.dev.verify/hub.sock")
    }

    /// A socket's path holds at most 103 bytes. Under /Users/, the lane verify's is 77 bytes and the
    /// user's name, so it fits every name of up to 26 characters.
    @Test("The lane verify's socket fits in 103 bytes for a user name of 26 characters")
    func theLaneVerifysSocketFits() {
        let home = URL(filePath: "/Users/" + String(repeating: "n", count: 26), directoryHint: .isDirectory)
        #expect(AppIdentity(bundleID: "net.c2coast.QotaFolio.dev.verify").hubSocket(home: home).path.utf8.count == 103)
    }

    @Test("Uninstall takes these places of the release, and never 1.0.0's container itself")
    func removeMyDataTakesTheReleasesPlaces() {
        let container = "Library/Containers/net.c2coast.QotaFolio/Data/"
        let group = "Library/Group Containers/NCCKY76LD4.group.net.c2coast.QotaFolio/Library/"
        let expected = [
            "Library/Application Support/net.c2coast.QotaFolio",
            "Library/Caches/net.c2coast.QotaFolio",
            "Library/HTTPStorages/net.c2coast.QotaFolio",
            "Library/HTTPStorages/net.c2coast.QotaFolio.binarycookies",
            "Library/Preferences/net.c2coast.QotaFolio.plist",
            container + "Library/Application Support/net.c2coast.QotaFolio",
            container + "Library/Caches/net.c2coast.QotaFolio",
            container + "Library/HTTPStorages/net.c2coast.QotaFolio",
            container + "Library/HTTPStorages/net.c2coast.QotaFolio.binarycookies",
            container + "Library/Preferences/net.c2coast.QotaFolio.plist",
            group + "Application Support/QotaFolio",
            group + "Preferences/NCCKY76LD4.group.net.c2coast.QotaFolio.plist",
        ]
        #expect(release.ownedPlaces(home: home).map(\.path) == expected.map { "/home-of-a-test/" + $0 })
    }

    @Test("Every name a development build owns differs from the release's")
    func aDevelopmentBuildOwnsNoNameOfTheRelease() {
        #expect(development.keychainService != release.keychainService)
        #expect(development.appGroupIdentifier != release.appGroupIdentifier)
        #expect(development.preferencesDomain != release.preferencesDomain)
        #expect(development.statusItemAutosaveName != release.statusItemAutosaveName)
        #expect(development.leaseFile(home: home) != release.leaseFile(home: home))
        #expect(development.historyStore(home: home) != release.historyStore(home: home))
        #expect(development.hubSocket(home: home) != release.hubSocket(home: home))
        #expect(development.legacyPreferencesFile(home: home) != release.legacyPreferencesFile(home: home))
        #expect(development.legacyFilesFolder(home: home) != release.legacyFilesFolder(home: home))
        #expect(development.legacySandboxFolder(home: home) != release.legacySandboxFolder(home: home))
    }

    @Test("Uninstall in a development build reaches no place of the release")
    func removingADevelopmentBuildLeavesTheRelease() {
        let releasePlaces = release.ownedPlaces(home: home).map(\.path)
        for place in development.ownedPlaces(home: home).map(\.path) {
            for kept in releasePlaces {
                #expect(place != kept && !place.hasPrefix(kept + "/") && !kept.hasPrefix(place + "/"))
            }
        }
    }

    /// A binary run outside its bundle has no bundle identifier. It used to be taken for the release, and opened
    /// the owner's sign-ins and store. It now has no identity, so `AppIdentity.current` refuses to start it.
    @Test("A bundle that declares no identifier has no identity")
    func aBundleWithNoIdentifierHasNone() throws {
        let folder = try Self.folder("no-identifier.app")
        #expect(AppIdentity(bundle: try #require(Bundle(url: folder))) == nil)
    }

    @Test("A bundle's identity is the identifier and the team it declares")
    func aBundlesIdentityIsWhatItDeclares() throws {
        let folder = try Self.folder("declares.app")
        let plist: [String: String] = ["CFBundleIdentifier": "net.c2coast.QotaFolio.dev.declares", "QotaFolioTeamIdentifier": "TEAM000001"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: folder.appending(path: "Contents/Info.plist"))
        #expect(AppIdentity(bundle: try #require(Bundle(url: folder)))
            == AppIdentity(bundleID: "net.c2coast.QotaFolio.dev.declares", teamIdentifier: "TEAM000001"))
    }

    /// A folder of its own for each test, so no bundle that Foundation keeps from another run is read.
    private static func folder(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "app-identity-\(UUID().uuidString)/\(name)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
        return folder
    }
}
