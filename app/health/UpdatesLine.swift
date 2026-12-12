import Foundation
import Kit

/// The line for updates, from `Updating`, as the updater says it. A build with no updater has no value and no line,
/// as an identity with no login item has no line for it. The part is not one a person sets up: the switch is on
/// until he turns it off, so the line is never a first step.
///
/// A copy that cannot update itself says so and says what a person does. When the person switched updates off, the
/// step is the button that switches them on. When the copy runs from a disk image or from its download folder, or the
/// updater cannot look, no switch helps, so the step is words alone.
public nonisolated enum UpdatesLine {
    public static func line(_ updating: Updating?) -> HealthLine? {
        func make(_ says: String, _ state: HealthLine.State, _ step: HealthLine.Step? = nil) -> HealthLine {
            HealthLine(part: .updates, title: "Updates", says: says, state: state, step: step)
        }
        switch updating {
        case nil:
            return nil
        case .automatic?:
            return make("QotaFolio looks for a new version every hour and installs it by itself.", .ok)
        case .off?:
            return make("QotaFolio does not update itself.", .off, .init(.updateAutomatically))
        case .readOnly?:
            return make(
                "QotaFolio is running from a disk image or from its download folder, not from the Applications folder, so it cannot update itself.", .needsYou,
                .init(words: "Quit QotaFolio, move it to the Applications folder, and open it from there.")
            )
        case .failing(let words)?:
            let said = words.allSatisfy(\.isWhitespace) ? "" : " The updater said: \(quoted(words))"
            return make(
                "QotaFolio cannot look for a new version.\(said)", .broken,
                .init(words: "If this goes on, download QotaFolio again to get future versions.")
            )
        }
    }
}
