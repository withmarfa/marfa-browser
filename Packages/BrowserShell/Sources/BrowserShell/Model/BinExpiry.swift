import BrowserDesign
import Foundation

/// When the Marfa deletes an item in the Bin for good: the date it gives, or the item's deleted time plus the days the
/// Bin keeps an item where it has given none.
enum BinExpiry {
    /// Whether the Bin's rule and its Expires column show: only for a setting that was read and lets items expire.
    static func shows(_ retentionDays: Int?) -> Bool { (retentionDays ?? 0) > 0 }

    /// How long an item has left, in calendar days: `In 60 days`, `Tomorrow`, or `Today` for one due today or past due,
    /// which goes at the Marfa's next purge.
    static func words(
        deleted: Date, retentionDays: Int, given: Date? = nil, now: Date = .now, calendar: Calendar = .current
    ) -> String {
        let expires = given ?? calendar.date(byAdding: .day, value: retentionDays, to: deleted) ?? deleted
        let left =
            calendar.dateComponents(
                [.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expires)
            ).day ?? 0
        switch left {
        case ...0: return Words.today.string
        case 1: return DesignWords.binExpiresTomorrow.string
        default: return String(localized: DesignWords.binExpires(inDays: left))
        }
    }
}
