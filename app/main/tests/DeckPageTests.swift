import Foundation
@testable import QotaFolioKit
import Testing

/// The page's folder in a bundle made in a temporary folder.
struct DeckPageTests {
    private func bundle(page files: [String]?) throws -> Bundle {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("deck-page-\(UUID().uuidString).bundle")
        let resources = root.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>test.deck</string></dict></plist>".utf8)
            .write(to: root.appendingPathComponent("Contents/Info.plist"))
        if let files {
            let page = resources.appendingPathComponent("deck")
            try FileManager.default.createDirectory(at: page, withIntermediateDirectories: true)
            for file in files { try Data().write(to: page.appendingPathComponent(file)) }
        }
        return try #require(Bundle(url: root))
    }

    @Test("A bundle that holds the page gives its folder")
    func theFolder() throws {
        let folder = try #require(DeckPage.folder(in: try bundle(page: ["index.html", "deck.js"])))

        #expect(folder.lastPathComponent == "deck")
    }

    @Test("A bundle with no page, or a folder with no entry, gives nothing")
    func noPage() throws {
        #expect(DeckPage.folder(in: try bundle(page: nil)) == nil)
        #expect(DeckPage.folder(in: try bundle(page: ["deck.js"])) == nil)
    }
}
