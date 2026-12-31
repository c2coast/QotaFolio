import SwiftUI

/// The one clock the panel runs, gated on the surface being on screen: it builds its content again at
/// the start of each minute of the app's clock, the finest step the panel's words take.
///
/// It hands the content no moment. The content reads the present from the app's clock where it reads
/// the store, because a change of the store builds again only the part that read it, with whatever that
/// part captured: a moment handed down from here would be the minute's start, or the last time the
/// panel closed, and a reading newer than it would not be said until the next minute.
///
/// SwiftUI does not suspend a periodic `TimelineView` when its window leaves the screen, and the
/// panel's hosting controller outlives its window (`PanelRoot`), so the clock stops
/// itself when the surface is off screen.
struct PanelClock<Content: View>: View {
    @Environment(\.surfaceIsOnScreen) private var surfaceIsOnScreen
    @Environment(\.appClock) private var clock
    @ViewBuilder let content: () -> Content

    var body: some View {
        if surfaceIsOnScreen {
            TimelineView(EveryMinute(of: clock)) { _ in content() }
        } else {
            content()
        }
    }
}

/// `minuteStarts`, as SwiftUI takes a schedule.
private struct EveryMinute: TimelineSchedule {
    let clock: AppClock

    init(of clock: AppClock) {
        self.clock = clock
    }

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        minuteStarts(from: startDate, on: clock)
    }
}
