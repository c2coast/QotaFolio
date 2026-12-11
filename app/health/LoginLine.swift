import Foundation
import Kit

/// What the login item is, as macOS says it.
public nonisolated enum LoginFact: Equatable, Sendable {
    case on
    case off
    /// macOS waits for the person to approve QotaFolio in Login Items.
    case waitingForApproval
}

/// The line for opening at login. Only the release identity has a login item, so a development build and a lane
/// have no such line: its fact is nil, and the line is nil.
public nonisolated enum LoginLine {
    public static func line(_ fact: LoginFact?) -> HealthLine? {
        func make(_ says: String, _ state: HealthLine.State, _ step: HealthLine.Step? = nil) -> HealthLine {
            HealthLine(part: .login, title: "Open at login", says: says, state: state, step: step)
        }
        switch fact {
        case nil:
            return nil
        case .on?:
            return make("QotaFolio opens when you log in.", .ok)
        case .off?:
            return make(
                "QotaFolio does not open when you log in.", .needsYou,
                .init(words: "Turn on Open QotaFolio at login in QotaFolio's Settings.", action: .openAtLogin)
            )
        case .waitingForApproval?:
            return make(
                "macOS is waiting for you to approve QotaFolio in Login Items.", .needsYou,
                .init(words: "Open System Settings, go to Login Items, and turn QotaFolio on.", action: .openLoginItemsSettings)
            )
        }
    }
}
