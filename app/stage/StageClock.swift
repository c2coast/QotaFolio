#if DEBUG
import Foundation

/// Where a stage's clock stands: the recording it runs, the recording's moment and zone, and the
/// Mac's time at which the lane first ran it.
///
/// It is kept beside the store, in the identity's support folder, and written once, when the stage
/// first seeds the store. Every later launch of the lane, and every `qota` of it, reads it, so they
/// all run on the clock the store's times were written by: the moment at the first launch, and on
/// from there at the Mac's pace.
public nonisolated struct StageClock: Codable, Hashable, Sendable {
    public let recording: String
    public let moment: Date
    public let zone: String
    public let started: Date

    public init(recording: String, moment: Date, zone: String, started: Date) {
        (self.recording, self.moment, self.zone, self.started) = (recording, moment, zone, started)
    }

    /// The app's clock: the moment when the Mac's clock said `started`.
    public var clock: AppClock {
        AppClock(saying: moment, at: started)
    }

    /// The file, beside the store.
    public static func file(besideStore store: URL) -> URL {
        store.deletingLastPathComponent().appending(path: "stage.json", directoryHint: .notDirectory)
    }

    /// The stage's clock kept in this file, or none when there is no file.
    public static func read(_ file: URL) throws -> StageClock? {
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(StageClock.self, from: Data(contentsOf: file))
    }

    public func write(_ file: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(self).write(to: file, options: .atomic)
    }

    /// Puts this process in the recording's zone, before anything reads a zone: every time the app
    /// says is then said on the recording's clock face.
    public func enterZone() {
        setenv("TZ", zone, 1)
        tzset()
        NSTimeZone.resetSystemTimeZone()
        if let zone = TimeZone(identifier: zone) {
            NSTimeZone.default = zone
        }
    }
}
#endif
