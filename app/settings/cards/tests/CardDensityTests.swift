import Foundation
@testable import QotaFolioKit
import Testing

/// The choice on invented defaults, each a file of its own in the test's folder in the temporary folder, so that no test
/// leaves a file in ~/Library/Preferences. The folder goes when the test ends.
@MainActor
final class CardDensityTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "card-density-tests-\(UUID().uuidString)", directoryHint: .isDirectory)

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: folder.appending(path: UUID().uuidString).path)!
    }

    @Test("The cards are regular until the person makes them compact")
    func regularByDefault() {
        #expect(CardDensityChoice(defaults: defaults()).density == .regular)
    }

    @Test("A choice is kept in the defaults under one key, and the next start reads it")
    func theChoiceIsKept() {
        let kept = defaults()
        CardDensityChoice(defaults: kept).density = .compact

        #expect(kept.string(forKey: "settings.panel.cardDensity.v1") == "compact")
        #expect(CardDensityChoice(defaults: kept).density == .compact)

        CardDensityChoice(defaults: kept).density = .regular
        #expect(CardDensityChoice(defaults: kept).density == .regular)
    }

    @Test("A word this version does not know is read as regular, and stays until the person chooses")
    func anUnknownWord() {
        let later = defaults()
        later.set("roomy", forKey: CardDensityChoice.key)

        #expect(CardDensityChoice(defaults: later).density == .regular)
        #expect(later.string(forKey: CardDensityChoice.key) == "roomy")
    }
}
