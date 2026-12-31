import SwiftUI

/// A countdown of a sign-in: its content, drawn again at each of its dates, for as long as the view is there. The device
/// code's step and the failed step decide when one is there, by whether their surface is on screen.
///
/// SwiftUI's own timeline runs it. `tools/signin-places` sets `countdown` in the environment, and is then told when a
/// countdown starts and when it stops, and the content is drawn with no ticks, so that no second of the Mac's is in what it
/// writes.
struct Countdown<Content: View>: View {
    /// Worked out each time that the timeline is made, because the steps' sequences count as they are read.
    private let dates: () -> UnfoldFirstSequence<Date>
    private let content: (Date) -> Content
    @Environment(\.countdown) private var instead

    init(_ dates: @autoclosure @escaping () -> UnfoldFirstSequence<Date>, @ViewBuilder content: @escaping (Date) -> Content) {
        (self.dates, self.content) = (dates, content)
    }

    var body: some View {
        if let instead {
            content(Date())
                .onAppear { instead.changes(true) }
                .onDisappear { instead.changes(false) }
        } else {
            TimelineView(.explicit(dates())) { context in
                content(context.date)
            }
        }
    }
}

extension EnvironmentValues {
    /// What is told that a countdown starts, true, or stops, in place of SwiftUI's timeline. None in the app.
    @Entry var countdown: Instead<Bool>?
}
