import Foundation

/// What the process tells macOS while a poll is in the air.
///
/// `NSActivityUserInitiatedAllowingIdleSystemSleep` says the user is waiting: it exempts the
/// process from App Nap and from timer throttling, and it also carries
/// `NSActivitySuddenTerminationDisabled` and `NSActivityAutomaticTerminationDisabled`. For the
/// poll behind an open panel or a pressed Refresh that is exactly true. Asserting it for every
/// flight — including a thirty-minute-tier refresh of a menu bar nobody is looking at — suppresses
/// precisely the App Nap that makes an agent like this cheap to run.
///
/// `NSActivityBackground` is what the system wants to hear from a menu-bar agent doing periodic
/// maintenance, and `PollingPolicy.isAttention(_:)` already draws the line between the two.
@MainActor public final class AppNapLease: ProcessActivityLeasing {
    private var token: NSObjectProtocol?

    public init() {}

    public var isHeld: Bool {
        token != nil
    }

    /// What the lease is currently claiming: `true` for the assertion that suppresses App Nap,
    /// `false` for the background one, `nil` while nothing is held. Readable because a control
    /// this cheap to get wrong should be able to say what it is doing.
    public private(set) var heldAsUserInitiated: Bool?

    public func begin(reason: StaticString, isUserInitiated: Bool) {
        // An attention poll starting behind a scheduled one upgrades the assertion rather than
        // being ignored: the lease is one token for the whole process, so the claim it carries
        // has to be the strongest claim any flight in the air has. The reverse is not an
        // upgrade — a scheduled poll joining an attention one changes nothing.
        let previous = token
        if previous != nil, !(isUserInitiated && heldAsUserInitiated != true) { return }

        // The new assertion is taken before the old one is released, so an upgrade never leaves
        // the process momentarily unasserted.
        token = ProcessInfo.processInfo.beginActivity(
            options: isUserInitiated ? .userInitiatedAllowingIdleSystemSleep : .background,
            reason: reason.description
        )
        heldAsUserInitiated = isUserInitiated
        if let previous {
            ProcessInfo.processInfo.endActivity(previous)
        }
    }

    public func end() {
        guard let token else { return }
        ProcessInfo.processInfo.endActivity(token)
        self.token = nil
        heldAsUserInitiated = nil
    }

    isolated deinit {
        if let token {
            ProcessInfo.processInfo.endActivity(token)
        }
    }
}
