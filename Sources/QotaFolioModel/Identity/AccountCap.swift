import Foundation

// One spelling of the cap. Written out as a literal it would sit in the catalog's guard, in the
// error it throws, in the sentence that refuses one account more and again in a test: places that
// have to be changed together and no way to notice when they are not.
//
// It bounds what a person can add and nothing else: `AccountCatalog.reserveAddSlot` is its one
// guard. No store and no reader refuses a longer list, so a build with a lower cap still opens the
// list this one wrote, shows every account of it, and only declines to add another.
public nonisolated let qotaFolioMaximumAccounts = 20

/// The cap as a sentence says it, "twenty", from the one number above.
public nonisolated let qotaFolioMaximumAccountsInWords = spelledOut(qotaFolioMaximumAccounts)

/// A count as a sentence says it, "five" for 5, in English as every sentence of the app is.
public nonisolated func spelledOut(_ count: Int) -> String {
    let words = NumberFormatter()
    words.numberStyle = .spellOut
    words.locale = Locale(identifier: "en")
    return words.string(from: count as NSNumber) ?? String(count)
}
