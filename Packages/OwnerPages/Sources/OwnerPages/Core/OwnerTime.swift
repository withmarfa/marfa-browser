import Foundation

/// The time format every owner table's cells share, so Jobs and Activity show a time the same way.
enum OwnerTime {
    /// A time for a table cell: the time of day when it is today, "Tomorrow, 03:00" when it is tomorrow, and the day
    /// otherwise.
    static func tableWhen(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return time }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
            calendar.isDate(date, inSameDayAs: tomorrow)
        {
            return Words.jobTomorrowAt(time)
        }
        return Words.jobDayTime(Words.day(date), time)
    }
}
