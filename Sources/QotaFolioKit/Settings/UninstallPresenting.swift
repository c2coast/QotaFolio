import Observation
import QotaFolioCore

public nonisolated enum UninstallPresentationState: Equatable, Sendable {
    case idle
    case confirmation
    case removing
    /// The removal ran. `problems` is empty when every step went.
    case finished(problems: [UninstallStep])
}

@MainActor public protocol UninstallPresenting: AnyObject, Observable {
    var state: UninstallPresentationState { get }
    func requestConfirmation()
    func cancelConfirmation()
    func confirmRemoval()
    func showApplicationInFinder()
    func quitAfterRemoval()
}
