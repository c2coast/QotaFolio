import Foundation
import Kit

/// The line for QotaFolio itself: its version, and whether it runs. Only `qota doctor` prints it, and it is the one
/// line that works when the app is not running, so `qota` makes it too, from what it knows of the app it ships in.
public nonisolated enum AppLine {
    /// `version` is the app's, such as `1.12.0`.
    public static func line(version: String, running: Bool) -> HealthLine {
        guard running else {
            return HealthLine(
                part: .app, title: "QotaFolio", says: "QotaFolio \(version) is not running.", state: .needsYou,
                step: .init(words: "Open QotaFolio from the Applications folder, then run qota doctor again.")
            )
        }
        return HealthLine(part: .app, title: "QotaFolio", says: "QotaFolio \(version) is running.", state: .ok)
    }
}
