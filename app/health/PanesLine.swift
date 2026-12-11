import Foundation
import Kit

/// The line for reading iTerm2's panes, from `PaneAccess`: allowed, or not. macOS lists an app under Accessibility only
/// once the app has asked, so the step's button asks the system's own question first and then opens System Settings at
/// the pane: on a new Mac, after a person said no, and with an entry gone stale. The app cannot tell a stale entry,
/// which macOS keeps against an older build's signature, from a switch that is off: both answer no. So the step's words
/// cover both. A build that `Asker` refuses never asks, so no switch can allow it: its line says why, and offers no
/// step, because nothing in System Settings changes it.
public nonisolated enum PanesLine {
    static let title = "Reading iTerm2's panes"

    /// `paneNames` are the names of the pane of System Settings where a person allows the app, for this macOS, the
    /// likeliest first: `AccessSettings.paneNames`. `mayAsk` is `PaneAccess.mayAsk`.
    public static func line(isAllowed: Bool, mayAsk: Bool = true, paneNames: [String]) -> HealthLine {
        guard mayAsk else {
            return HealthLine(
                part: .panes, title: title,
                says: "This build is not the signed release, so it never reads iTerm2's panes. The Deck sits over the window, not on the agents' rows.",
                state: .off
            )
        }
        guard isAllowed else {
            let under = paneNames.joined(separator: " or ")
            return HealthLine(
                part: .panes, title: title,
                says: "QotaFolio is not allowed to read iTerm2's panes, so the Deck sits over the window, not on the agents' rows.",
                state: .needsYou,
                step: .init(
                    .allowPanes,
                    words: "Turn QotaFolio on in System Settings, under \(under). If it is on already, remove it with the minus button, then press Allow… again."
                )
            )
        }
        return HealthLine(part: .panes, title: title, says: "QotaFolio is allowed to read iTerm2's panes, so the Deck sits on the agents' rows.", state: .ok)
    }
}
