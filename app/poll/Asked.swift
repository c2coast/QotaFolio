import Foundation
import Kit

nonisolated extension Asking.Trigger {
    /// The word the store keeps for what made the app ask. An asking for work is the pace's own, and is kept as
    /// `scheduled`, so the store has no word of its own for it.
    public init(_ trigger: PollTrigger) {
        switch trigger {
        case .scheduled, .work: self = .scheduled
        case .panelOpened: self = .panelOpened
        case .wake: self = .wake
        case .networkRestored: self = .networkRestored
        case .manual: self = .manual
        case .accountAdded: self = .accountAdded
        }
    }
}
