import Foundation
import Kit

/// The line for reading iTerm2's panes, from `PaneAccess`: allowed, not allowed, or never asked. The app cannot tell
/// an entry that went stale, which macOS keeps against an older build's signature, from a switch that is off: both
/// answer no. So the step's words cover both. A build that `Asker` refuses never asks, so no switch can allow it: its
/// line says why, and offers no step, because nothing in System Settings changes it.
public nonisolated enum PanesLine {
    /// `paneNames` are the names of the pane of System Settings where a person allows the app, for this macOS, the
    /// likeliest first: `AccessSettings.paneNames`. `mayAsk` is `PaneAccess.mayAsk`.
    public static func line(isAllowed: Bool, mayAsk: Bool = true, paneNames: [String]) -> HealthLine {
        guard mayAsk else {
            return HealthLine(
                part: .panes, title: "iTerm2's panes",
                says: "This build of QotaFolio is not the signed release, so it never asks to read iTerm2's panes, and the Deck lies over the window and not on the agents' rows.",
                state: .off
            )
        }
        guard isAllowed else {
            let under = paneNames.joined(separator: " or ")
            return HealthLine(
                part: .panes, title: "iTerm2's panes",
                says: "QotaFolio may not read iTerm2's panes, so the Deck lies over the window and not on the agents' rows.",
                state: .needsYou,
                step: .init(
                    .openAccessSettings,
                    words: "Open System Settings and turn QotaFolio on under \(under). If it is on already, select it, remove it with the minus button, and allow it again."
                )
            )
        }
        return HealthLine(part: .panes, title: "iTerm2's panes", says: "QotaFolio may read iTerm2's panes, so the Deck lies on the agents' rows.", state: .ok)
    }
}
