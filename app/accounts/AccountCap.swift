// One spelling of the cap. Written out as a literal it would sit in the catalog's guard, in the
// error it throws, in the sentence that refuses one account more: places that
// have to be changed together and no way to notice when they are not.
//
// It bounds what a person can add and nothing else: `AccountCatalog.reserveAddSlot` is its one
// guard, and what is offered before a press reads `isFull`. Nothing that reads the list refuses a
// longer one.
public nonisolated let qotaFolioMaximumAccounts = 20

public extension AccountCataloging {
    /// Whether the list has no place for one account more, counting its rows and the adds under way, which have no row yet.
    var isFull: Bool { accounts.count + pendingReservationCount >= qotaFolioMaximumAccounts }
}
