// What the host's tests share: their own page in page/, read from the source tree, a value to show it, a host
// loaded on it, and the colour of one pixel of a picture.
import AppKit
import DeckHost
import Foundation
import Testing

enum Page {
    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "page")

    /// A host on the tests' page, loaded. The test holds it for as long as it asks it.
    @MainActor
    static func host(_ size: CGSize = CGSize(width: 320, height: 260), look: Look = Look(), folder: URL = folder) async throws -> DeckHost {
        let host = DeckHost(folder: folder, size: size, look: look)
        try await host.load()
        return host
    }
}

/// What the tests show the page: a shape like the Deck's cards, with each kind of JSON value in it.
struct Shown: Codable, Equatable {
    struct Card: Codable, Equatable {
        let name: String
        let failed: Bool
        let percent: Int
        let ratio: Double
        let reason: String?
        let words: [String]
    }

    let cards: [Card]

    static let three = Shown(cards: [
        Card(name: "Reads the plan", failed: false, percent: 49, ratio: 0.5, reason: nil, words: ["opus", "high"]),
        Card(name: "Writes \"the host\" \\ 日本語 ✓", failed: true, percent: 80, ratio: 0.125, reason: "exit 1", words: []),
        Card(name: "Checks", failed: false, percent: 0, ratio: 1, reason: nil, words: ["sonnet"]),
    ])
}

/// One pixel of a PNG, from the top left, as red, green, blue and alpha from 0 to 1.
struct Pixel {
    let red, green, blue, alpha: Double

    init(_ png: Data, x: Int, y: Int) throws {
        let color = try #require(NSBitmapImageRep(data: png)?.colorAt(x: x, y: y))
        (red, green, blue, alpha) = (color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent)
    }

    /// A PNG's width and height in pixels.
    static func size(_ png: Data) throws -> [Int] {
        let image = try #require(NSBitmapImageRep(data: png))
        return [image.pixelsWide, image.pixelsHigh]
    }
}
