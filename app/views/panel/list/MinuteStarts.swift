import Foundation

/// When the panel's clock draws the cards again: at the start of each minute of the app's clock, from the minute that holds
/// `start`. Each is given as the Mac's time when the app's clock reaches it. On the Mac's own clock they are the minutes that
/// SwiftUI's `.everyMinute` gives. `PanelClock` runs on them.
nonisolated func minuteStarts(from start: Date, on clock: AppClock) -> UnfoldFirstSequence<Date> {
    let minute = (clock.time(ofMac: start).timeIntervalSince1970 / 60).rounded(.down) * 60
    return sequence(first: clock.macTime(of: Date(timeIntervalSince1970: minute))) { $0.addingTimeInterval(60) }
}
