import Foundation
import Kit
import Observation
import SwiftUI

/// Which alerts a person wants: all of them by default, and none for an account they have
/// switched off. Persisted in the app's own defaults domain.
@MainActor @Observable public final class AlertPreferences {
    private var enabled: Bool
    public private(set) var mutedAccountIDs: Set<AccountID>

    @ObservationIgnored private let defaults: UserDefaults

    public static let enabledKey = "settings.alerts.enabled.v1"
    public static let mutedAccountIDsKey = "settings.alerts.mutedAccountIDs.v1"

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        // The Mac keeps the list in lower case, and an account's id is in upper case. As text the two do not meet, so an id
        // taken as it is kept would bring back every alert the person muted.
        mutedAccountIDs = Set(
            (defaults.stringArray(forKey: Self.mutedAccountIDsKey) ?? []).compactMap { raw in
                UUID(uuidString: raw).map { AccountID($0.uuidString) }
            }
        )
    }

    /// The master switch.
    public var isEnabled: Bool {
        get { enabled }
        set {
            guard newValue != enabled else { return }
            enabled = newValue
            defaults.set(newValue, forKey: Self.enabledKey)
        }
    }

    /// Whether alerts about this account are wanted: the master switch and the account's own.
    public func isEnabled(for accountID: AccountID) -> Bool {
        enabled && !mutedAccountIDs.contains(accountID)
    }

    public func setEnabled(_ wanted: Bool, for accountID: AccountID) {
        var next = mutedAccountIDs
        if wanted { next.remove(accountID) } else { next.insert(accountID) }
        guard next != mutedAccountIDs else { return }
        mutedAccountIDs = next
        // In lower case, as every version has kept it.
        defaults.set(next.map { $0.rawValue.lowercased() }.sorted(), forKey: Self.mutedAccountIDsKey)
    }

    public func enabledBinding() -> Binding<Bool> {
        Binding(get: { self.isEnabled }, set: { self.isEnabled = $0 })
    }

    public func enabledBinding(for accountID: AccountID) -> Binding<Bool> {
        Binding(
            get: { !self.mutedAccountIDs.contains(accountID) },
            set: { self.setEnabled($0, for: accountID) }
        )
    }
}
