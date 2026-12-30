import QotaFolioKit

/// The two rules of a sign-in's place that the runtime holds itself, moved here from `ProductionAppRuntime` as they stood
/// there, so that a tool can compile them: nothing outside the app can link the runtime.
@MainActor enum SignInWiring {
    /// What Escape does to the flow on the panel. The panel's own prompt is asked first, by the panel's monitor.
    static func escape(_ accountLifecycle: any AddFlowPresenting) -> () -> Bool {
        { [weak accountLifecycle] in
            guard let accountLifecycle else { return false }
            switch accountLifecycle.activeFlow {
            case .some(.failed):
                accountLifecycle.acknowledgeFailure()
                return true
            case .some:
                accountLifecycle.cancelActiveFlow()
                return true
            case nil:
                return false
            }
        }
    }

    /// Whether a new version waits to install because the person uses QotaFolio outside its windows.
    static func inUse(_ store: any AccountsStoring, _ accountLifecycle: any AddFlowPresenting) -> Bool {
        UpdateHold.holds(panelIsOpen: store.isPanelVisible, step: accountLifecycle.activeFlow)
    }
}
