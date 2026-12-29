// Where the Deck's page is inside the app's bundle: the folder `deck/` of its Resources, which the app copies
// from the repository's `deck/`. `DeckHost` serves that folder, and `DeckHost.entry` is the file it must hold.
import Foundation

public nonisolated enum DeckPage {
    /// The folder of the page in `bundle`, or nil when the bundle holds no page.
    public static func folder(in bundle: Bundle = .main) -> URL? {
        guard let folder = bundle.url(forResource: "deck", withExtension: nil) else { return nil }
        let entry = folder.appendingPathComponent("index.html")
        return FileManager.default.fileExists(atPath: entry.path) ? folder : nil
    }
}
