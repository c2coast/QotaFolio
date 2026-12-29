import Foundation
import Kit

/// The accounts a person hid in Settings. The panel, the menu-bar batteries and `qota` leave them out.
///
/// The app keeps the list in its preferences domain, and `qota` reads that domain by its name. Both read the key and
/// the list's shape here, so the two cannot drift apart. Version 1.0.0 wrote the same key in the same shape.
public nonisolated enum HiddenAccounts {
    static let key = "settings.accountVisibility.hiddenAccountIDs.v1"

    /// The ids in a stored list. A string that is not an id is skipped. The list is kept in lower case and an account's id is
    /// in upper case, so the case is raised here: as text the two would not meet, and every hidden account would come back.
    static func ids(stored: [String]?) -> Set<AccountID> {
        Set((stored ?? []).compactMap { UUID(uuidString: $0).map { AccountID($0.uuidString) } })
    }

    /// The list to store: each id in lower case, sorted, so one set always writes the same list.
    static func stored(_ ids: Set<AccountID>) -> [String] {
        ids.map { $0.rawValue.lowercased() }.sorted()
    }

    /// The hidden ids in the domain of `defaults`.
    public static func ids(in defaults: UserDefaults) -> Set<AccountID> {
        ids(stored: defaults.stringArray(forKey: key))
    }

    /// Stores `ids` in the domain of `defaults`.
    public static func store(_ ids: Set<AccountID>, in defaults: UserDefaults) {
        defaults.set(stored(ids), forKey: key)
    }
}
