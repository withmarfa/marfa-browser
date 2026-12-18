import Foundation

/// Spells the times and dates a list shows, in the order and clock of the Mac's region.
enum ShellDates {
    /// When an item changed, as short as the day allows: the time today, `Yesterday`, the day and month this year, and
    /// the year as well before that.
    static func when(
        _ date: Date, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return format(date, "jmm", calendar, locale)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return Words.yesterday.string
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return format(date, "dMMM", calendar, locale)
        }
        return format(date, "dMMMy", calendar, locale)
    }

    /// When an item went to the Bin: the day and the time for today, and the date for any other day.
    static func deleted(
        _ date: Date, now: Date = .now, calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String {
        guard calendar.isDate(date, inSameDayAs: now) else {
            return when(date, now: now, calendar: calendar, locale: locale)
        }
        let time = format(date, "jmm", calendar, locale)
        return Words.todayWithTime(time)
    }

    /// A day with no time, in the form of `locale`; the year follows for a day from an earlier year.
    static func day(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return format(date, sameYear ? "dMMM" : "dMMMy", calendar, locale)
    }

    /// A day with no time, as a task's card shows it: the day and month within six months of `now`, and only the month
    /// and year further away, so the date fits beside the task's status.
    static func nearDay(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        format(date, isNear(date, now, calendar) ? "dMMM" : "MMMy", calendar, locale)
    }

    /// A month with no day, as a task's card shows it: the year follows only for a month more than six months away.
    static func nearMonth(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        format(date, isNear(date, now, calendar) ? "MMMM" : "MMMMy", calendar, locale)
    }

    private static func isNear(_ date: Date, _ now: Date, _ calendar: Calendar) -> Bool {
        let months = calendar.dateComponents([.month], from: calendar.startOfDay(for: now), to: date).month ?? .max
        return abs(months) < 6
    }

    /// A year alone, such as `2027`.
    static func year(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        format(date, "y", calendar, locale)
    }

    /// The day and the time, as the panel shows them: `Today` or `Yesterday` or the date, then the time.
    static func dayAndTime(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let time = format(date, "jmm", calendar, locale)
        if calendar.isDate(date, inSameDayAs: now) { return Words.dayAndTime(Words.today.string, time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return Words.dayAndTime(Words.yesterday.string, time)
        }
        return Words.dayAndTime(day(date, now: now, calendar: calendar, locale: locale), time)
    }

    /// The time of day, for a row under the heading of its day.
    static func timeOfDay(
        _ date: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        format(date, "jmm", calendar, locale)
    }

    /// An event's day as a calendar's page shows it: the month's short name and the day of the month.
    static func calendarPage(
        _ date: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> (month: String, day: String) {
        (format(date, "MMM", calendar, locale), format(date, "d", calendar, locale))
    }

    /// The weekday, and the time when there is one, as under an event's calendar page: `Wed 10:30`.
    static func weekday(
        _ date: Date, withTime: Bool, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        format(date, withTime ? "EEEjmm" : "EEE", calendar, locale)
    }

    /// `template` is a set of date fields, which the locale orders and punctuates, and `j` its own clock.
    private static func format(_ date: Date, _ template: String, _ calendar: Calendar, _ locale: Locale) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
