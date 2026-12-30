// One spelling of the cap. Written out as a literal it would sit in the catalog's guard, in the
// error it throws, in the sentence that refuses one account more and again in a test: places that
// have to be changed together and no way to notice when they are not.
//
// It bounds what a person can add and nothing else: `AccountCatalog.reserveAddSlot` is its one
// guard. No store and no reader refuses a longer list, so a build with a lower cap still opens the
// list this one wrote, shows every account of it, and only declines to add another. A build before
// this one also draws a battery for every account of that list, and macOS may hide a menu-bar item
// that wide.
public nonisolated let qotaFolioMaximumAccounts = 20
