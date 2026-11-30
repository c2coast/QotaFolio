import Foundation

/// The app's one clock: the time every part of the app says and decides by.
///
/// It is the Mac's clock, or the Mac's clock moved by a fixed offset. A Debug build on a recording
/// runs on a moved clock, so it stands at the recording's moment when it starts and goes on from
/// there at the Mac's pace. The offset is decided once, before anything reads the time, and every
/// part of the app is handed the same clock.
public nonisolated struct AppClock: Hashable, Sendable {
    /// How far the app's time stands ahead of the Mac's, in seconds.
    public let offset: TimeInterval

    /// The Mac's own clock.
    public static let mac = AppClock(offset: 0)

    public init(offset: TimeInterval) {
        self.offset = offset
    }

    /// The clock that says `moment` when the Mac's clock says `macTime`.
    public init(saying moment: Date, at macTime: Date) {
        offset = moment.timeIntervalSince(macTime)
    }

    public func now() -> Date {
        time(ofMac: Date())
    }

    /// A time of the Mac's clock, as this clock says it.
    public func time(ofMac macTime: Date) -> Date {
        macTime.addingTimeInterval(offset)
    }

    /// When the Mac's clock says what this clock says at `time`: the time a timer is set for.
    public func macTime(of time: Date) -> Date {
        time.addingTimeInterval(-offset)
    }
}
