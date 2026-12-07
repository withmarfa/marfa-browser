import Foundation

/// Spells the times and dates a list shows, in 24-hour time and UK order.
enum ShellDates {
    /// When an item changed, as short as the day allows: the time today, `Yesterday`, the day and month this year, and
    /// the year as well before that.
    static func when(
        _ date: Date, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_GB")
    ) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return format(date, "HH:mm", calendar, locale)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return String(localized: "Yesterday", bundle: .module)
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return format(date, "d MMM", calendar, locale)
        }
        return format(date, "d MMM y", calendar, locale)
    }

    /// When an item went to the Bin: the day and the time for today, and the date for any other day.
    static func deleted(
        _ date: Date, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = Locale(identifier: "en_GB")
    ) -> String {
        guard calendar.isDate(date, inSameDayAs: now) else {
            return when(date, now: now, calendar: calendar, locale: locale)
        }
        let time = format(date, "HH:mm", calendar, locale)
        return String(localized: "Today, \(time)", bundle: .module)
    }

    /// The time of day, for a row under the heading of its day.
    static func timeOfDay(
        _ date: Date, calendar: Calendar = .current, locale: Locale = Locale(identifier: "en_GB")
    ) -> String {
        format(date, "HH:mm", calendar, locale)
    }

    private static func format(_ date: Date, _ pattern: String, _ calendar: Calendar, _ locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}
