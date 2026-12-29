import Foundation

public nonisolated extension Locale {
    /// Whether the person's clock runs to twelve, "9:00 PM", as `qota` hands it to the time words. The
    /// app's words take it from the locale by the same rule, `TimeWords(locale:timeZone:now:)`.
    var clockIsTwelveHour: Bool { hourCycle == .oneToTwelve || hourCycle == .zeroToEleven }
}
