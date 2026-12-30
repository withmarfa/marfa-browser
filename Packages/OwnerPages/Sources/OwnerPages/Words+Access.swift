import Foundation
import MarfaAPI

/// The words of You, Sign-ins, Apps and Keys that hold a name, a count or a time.
extension Words {
    /// The catalog keys of the words below.
    static let accessFormattedKeys: Set<String> = [
        "time.todayTime", "time.yesterdayTime", "time.inDays", "you.passkeysCaption", "you.passkeyAdded",
        "you.passkeyAddedUsed", "you.removePasskeyTitle", "signIns.endTitle", "signIns.keysMade", "apps.items",
        "apps.approved", "apps.revokeKeysDetail", "apps.deleteOwnDataDetail", "apps.disconnectTitle",
        "apps.deleteDataTitle", "apps.removed", "apps.removedLeft", "apps.giveDataMessage", "apps.lessAccessMessage",
        "apps.dataTitle", "apps.dataTypeCount", "keys.accessAll", "keys.accessType", "keys.accessTypes",
        "keys.accessTasks", "keys.accessWithTasks", "keys.lessAccessMessage", "keys.changeExpiryMessage",
        "keys.revokeTitle", "access.appData", "access.typesUnder", "access.linksUnder", "access.detailsUnder",
    ]

    private static func words(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: value, bundle: bundle))
    }

    // MARK: Time

    /// "Today, 09:12", "Yesterday, 21:31", "4 Dec" or "5 Dec 2027", for when something was last used.
    static func lastUsed(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date else { return timeNever.string }
        if now.timeIntervalSince(date) < 60, date <= now { return timeNow.string }
        let time = date.formatted(.dateTime.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return todayTime(time) }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return yesterdayTime(time)
        }
        return shortDay(date, now: now, calendar: calendar)
    }

    /// "4 Dec" in this year, "5 Dec 2027" in another.
    static func shortDay(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) { return day(date) }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// "today", "yesterday" or "3 Oct", inside a sentence.
    static func dayInSentence(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return timeTodayInSentence.string }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
            calendar.isDate(date, inSameDayAs: yesterday)
        {
            return timeYesterdayInSentence.string
        }
        return shortDay(date, now: now, calendar: calendar)
    }

    /// The days within which an expiry needs the owner.
    static let expirySoonDays = 7

    /// When something expires, and whether that is soon enough to need the owner: "In 5 days", or "5 Dec 2027".
    static func expiry(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> (words: String, isSoon: Bool)
    {
        guard let date else { return (timeNever.string, false) }
        let days =
            calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date))
            .day ?? 0
        guard days <= expirySoonDays else { return (shortDay(date, now: now, calendar: calendar), false) }
        switch days {
        case ..<1: return (timeToday.string, true)
        case 1: return (timeTomorrow.string, true)
        default: return (inDays(days), true)
        }
    }

    static func todayTime(_ time: String) -> String { words("time.todayTime", "Today, \(time)") }
    static func yesterdayTime(_ time: String) -> String { words("time.yesterdayTime", "Yesterday, \(time)") }
    static func inDays(_ count: Int) -> String { words("time.inDays", "In \(count) days") }

    // MARK: Access

    /// The words for a level of access.
    static func level(_ level: AccessLevel) -> String {
        switch level {
        case .write: accessReadAndEdit.string
        case .read: accessReadOnly.string
        case .none: accessNone.string
        case .other(let name): name
        }
    }

    static func accessAppData(_ app: String) -> String { words("access.appData", "\(app)’s own data") }
    static func accessTypesUnder(_ root: String) -> String { words("access.typesUnder", "All types under \(root)") }
    static func accessLinksUnder(_ root: String) -> String { words("access.linksUnder", "Links under \(root)") }
    static func accessDetailsUnder(_ name: String) -> String {
        words("access.detailsUnder", "Details kept under \(name)")
    }

    // MARK: You

    static func passkeysCaption(_ host: String) -> String {
        words("you.passkeysCaption", "Adding a passkey opens your browser. A passkey works only at \(host).")
    }

    static func passkeyAdded(_ day: String) -> String { words("you.passkeyAdded", "Added \(day).") }

    static func passkeyAddedUsed(_ day: String, _ used: String) -> String {
        words("you.passkeyAddedUsed", "Added \(day). Last used \(used).")
    }

    static func removePasskeyTitle(_ name: String) -> String { words("you.removePasskeyTitle", "Remove “\(name)”?") }

    // MARK: Sign-ins

    static func endTitle(_ name: String) -> String { words("signIns.endTitle", "End “\(name)”?") }

    static func keysMade(_ count: Int) -> String {
        words(
            "signIns.keysMade",
            """
            The \(count) keys it made, counting the keys those keys made, keep working unless you revoke them. \
            Keys you made as the owner keep working.
            """)
    }

    // MARK: Apps

    /// "6 items", or "1 item".
    static func itemCount(_ count: Int) -> String {
        count == 1 ? appsItemOne.string : words("apps.items", "\(count.formatted()) items")
    }

    static func approved(_ day: String) -> String { words("apps.approved", "Approved \(day)") }

    static func revokeKeysDetail(_ count: Int) -> String {
        words(
            "apps.revokeKeysDetail",
            """
            It made \(count) keys, counting the keys those keys made. They keep working unless you revoke them. \
            Keys you made as the owner keep working.
            """)
    }

    static func deleteOwnDataDetail(_ items: String) -> String {
        words("apps.deleteOwnDataDetail", "Deletes the \(items) it keeps for itself, for good.")
    }

    static func disconnectTitle(_ name: String) -> String { words("apps.disconnectTitle", "Disconnect “\(name)”?") }

    static func deleteDataTitle(_ name: String) -> String {
        words("apps.deleteDataTitle", "Delete the data “\(name)” keeps?")
    }

    static func removed(items: Int) -> String { words("apps.removed", "Deleted \(items.formatted()) items.") }

    static func removedLeft(_ items: Int, _ left: Int) -> String {
        words("apps.removedLeft", "Deleted \(items.formatted()) items. \(left.formatted()) are left.")
    }

    static func giveDataMessage(_ name: String) -> String {
        words(
            "apps.giveDataMessage",
            "The app you choose takes over the data “\(name)” keeps. Use this when the same app has a new identity.")
    }

    static func appsLessAccessMessage(_ name: String) -> String {
        words("apps.lessAccessMessage", "Turn off what “\(name)” no longer needs. You can’t give it more here.")
    }

    static func dataTitle(_ name: String) -> String { words("apps.dataTitle", "Data “\(name)” Keeps") }

    static func dataTypeCount(_ type: String, _ items: String) -> String {
        words("apps.dataTypeCount", "\(type): \(items)")
    }

    // MARK: Keys

    static func accessAll(_ level: String) -> String { words("keys.accessAll", "All items: \(level)") }
    static func accessType(_ type: String, _ level: String) -> String { words("keys.accessType", "\(type): \(level)") }
    static func accessTypes(_ count: Int, _ level: String) -> String {
        words("keys.accessTypes", "\(count) types: \(level)")
    }
    static func accessTasks(_ count: Int) -> String { words("keys.accessTasks", "\(count) owner tasks") }
    static func accessWithTasks(_ items: String, _ tasks: String) -> String {
        words("keys.accessWithTasks", "\(items), and \(tasks)")
    }

    static func keysLessAccessMessage(_ label: String) -> String {
        words("keys.lessAccessMessage", "Choose what “\(label)” keeps. You can’t give it more here.")
    }

    static func changeExpiryMessage(_ label: String) -> String {
        words("keys.changeExpiryMessage", "Choose when “\(label)” stops working.")
    }

    static func revokeTitle(_ label: String) -> String { words("keys.revokeTitle", "Revoke “\(label)”?") }
}
