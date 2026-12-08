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
            return String(localized: "Yesterday", bundle: .module)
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
        return String(localized: "Today, \(time)", bundle: .module)
    }

    /// A day with no time, in the form of `locale`; the year follows for a day from an earlier year.
    static func day(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return format(date, sameYear ? "dMMM" : "dMMMy", calendar, locale)
    }

    /// The day and the time, as the panel shows them: `Today` or `Yesterday` or the date, then the time.
    static func dayAndTime(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let time = format(date, "jmm", calendar, locale)
        if calendar.isDate(date, inSameDayAs: now) { return ItemWords.dayAndTime(ItemWords.today, time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return ItemWords.dayAndTime(ItemWords.yesterday, time)
        }
        return ItemWords.dayAndTime(day(date, now: now, calendar: calendar, locale: locale), time)
    }

    /// The day and the time inside a sentence, as an item's heading says them: `today at 09:14`, `yesterday at 18:52`
    /// or `on 2 December at 15:02`, with the year for a day of an earlier year.
    static func inSentence(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let time = format(date, "jmm", calendar, locale)
        if calendar.isDate(date, inSameDayAs: now) { return ItemWords.todayAt(time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return ItemWords.yesterdayAt(time)
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        return ItemWords.onDayAt(format(date, sameYear ? "dMMMM" : "dMMMMy", calendar, locale), time)
    }

    /// The time of day, for a row under the heading of its day.
    static func timeOfDay(
        _ date: Date, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        format(date, "jmm", calendar, locale)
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
