import SwiftUI
import QotaFolioCore

/// How the card list tells the panel its height has changed.
///
/// A card whose content changes — a window the provider added, a state line, an instrument opened
/// — changes the height of the glass, and the panel's window is clear, so what is drawn in it is
/// the only outline AppKit has to work from. The list measures itself and calls this; the panel
/// publishes the new outline.
private struct RequestPanelResizeKey: EnvironmentKey {
    static let defaultValue: @MainActor () -> Void = {}
}

extension EnvironmentValues {
    var requestPanelResize: @MainActor () -> Void {
        get { self[RequestPanelResizeKey.self] }
        set { self[RequestPanelResizeKey.self] = newValue }
    }

    /// The person's locale, calendar and clock, as one value the words are spelled with.
    var sentenceStyle: SentenceStyle {
        SentenceStyle(locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// The app's one clock, which every time a window of the app says is said by. The runtime sets
    /// it on the panel and on the Settings window.
    @Entry public var appClock: AppClock = .mac
}

extension View {
    /// Every page and pane a view opens, through `openURL` or a `Link`, goes to the app's browser
    /// edge: the Mac's browser in the app, the stage's printer on a lane. The runtime sets it on the
    /// panel and on the Settings window.
    public func opening(through browser: any BrowserOpening) -> some View {
        environment(\.openURL, OpenURLAction { url in
            Task { _ = await browser.open(url) }
            return .handled
        })
    }
}

/// The one clock the panel runs, gated on the surface being on screen: it builds its content again at
/// the start of each minute of the app's clock, the finest step the panel's words take.
///
/// It hands the content no moment. The content reads the present from the app's clock where it reads
/// the store, because a change of the store builds again only the part that read it, with whatever that
/// part captured: a moment handed down from here would be the minute's start, or the last time the
/// panel closed, and a reading newer than it would not be said until the next minute.
///
/// SwiftUI does not suspend a periodic `TimelineView` when its window leaves the screen, and the
/// panel's hosting controller outlives its window (`PanelEnvironment.swift`), so the clock stops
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

/// The start of every minute of the app's clock, at the Mac's time that clock reaches it, from the
/// minute that holds the start: on the Mac's own clock, the minutes `.everyMinute` gives.
private struct EveryMinute: TimelineSchedule {
    let clock: AppClock

    init(of clock: AppClock) {
        self.clock = clock
    }

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> UnfoldFirstSequence<Date> {
        let minute = (clock.time(ofMac: startDate).timeIntervalSince1970 / 60).rounded(.down) * 60
        return sequence(first: clock.macTime(of: Date(timeIntervalSince1970: minute))) { $0.addingTimeInterval(60) }
    }
}
