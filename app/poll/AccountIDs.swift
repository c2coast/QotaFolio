import Foundation
import Kit
import QotaFolioModel

/// One account under its two ids: the app's, a UUID, and Kit's and the store's, the UUID as text in upper case.

nonisolated extension Kit.AccountID {
    /// The app's account, as Kit and the store name it: the UUID, upper case.
    public init(_ id: QotaFolioModel.AccountID) {
        self.init(id.rawValue.uuidString)
    }
}

nonisolated extension QotaFolioModel.AccountID {
    /// The app's account a Kit id names, absent for an id that is no UUID.
    public init?(_ id: Kit.AccountID) {
        guard let uuid = UUID(uuidString: id.rawValue) else { return nil }
        self.init(rawValue: uuid)
    }
}
