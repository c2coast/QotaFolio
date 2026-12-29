import Foundation
import Kit
import QotaFolioCore

nonisolated extension Asking.Trigger {
    /// The word the store keeps for what made the app ask. An asking for work is the pace's own, and is kept as
    /// `scheduled`: version 1.4.0 and every build since read the word strictly, and a word they do not know
    /// would stop them from opening the store.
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
