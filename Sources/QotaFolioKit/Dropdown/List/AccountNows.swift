import Foundation
import Kit
import QotaFolioModel

/// Each account's `AccountNow`, kept from one frame to the next. The list lays its cards out on every
/// hover and every frame of a carry, each at the present, and the Engine runs only when the minute
/// of the present, the account's readings or its newest asking have moved since it last ran. Within a
/// minute what it built stands, because the panel's words step by the minute.
///
/// The store hands out the same readings until a poll changes them, so the comparison is of one
/// array with itself, and costs nothing until they differ.
@MainActor final class AccountNows {
    private struct Built {
        let readings: [Reading]
        let asked: Asking?
        let minute: Double
        let zone: TimeZone
        let twelveHour: Bool
        let now: AccountNow?
    }

    private var built: [QotaFolioModel.AccountID: Built] = [:]

    func now(for id: QotaFolioModel.AccountID, readings: [Reading], asked: Asking?, words: TimeWords) -> AccountNow? {
        let minute = (words.now.timeIntervalSince1970 / 60).rounded(.down)
        if let kept = built[id], kept.minute == minute, kept.zone == words.calendar.timeZone,
           kept.twelveHour == words.twelveHour, kept.asked == asked, kept.readings == readings {
            return kept.now
        }
        let now = AccountNow(readings: readings, asked: asked, words: words)
        built[id] = Built(readings: readings, asked: asked, minute: minute, zone: words.calendar.timeZone, twelveHour: words.twelveHour, now: now)
        return now
    }
}
