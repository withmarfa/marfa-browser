import Foundation

/// The owner pages' words that take a number or a name.
///
/// Each is a key in the String Catalog listed in ``Words/formattedKeys``.
extension Words {
    /// How many subtypes a type has, after its name.
    static func typeSubtypeCount(_ count: Int) -> String {
        String(localized: LocalizedStringResource("type.subtypeCount", defaultValue: "(\(count))", bundle: bundle))
    }

    static func activityKept(_ days: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "activity.kept", defaultValue: "Kept for \(days) days.", bundle: bundle))
    }

    /// "3 items", for any count but one.
    static func activityItems(_ count: Int) -> String {
        String(localized: LocalizedStringResource("activity.items", defaultValue: "\(count) items", bundle: bundle))
    }

    /// "3 edges", for any count but one.
    static func activityEdges(_ count: Int) -> String {
        String(localized: LocalizedStringResource("activity.edges", defaultValue: "\(count) edges", bundle: bundle))
    }

    /// That the Marfa may still list this Mac's copy of a folder, and the command that takes it off.
    static func foldersCopyListed(folder: String, copy: String) -> String {
        String(
            localized: LocalizedStringResource(
                "folders.copyListed",
                defaultValue:
                    "Your Marfa may still list this Mac’s copy of the folder. The command marfa folders withdraw \(folder) \(copy) takes it off the list.",
                bundle: bundle))
    }

    static func unsentChanges(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "folders.unsent", defaultValue: "Stopped. \(count) changes did not reach your Marfa.", bundle: bundle))
    }

    static func jobEverySeconds(_ seconds: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "job.every.seconds", defaultValue: "Every \(seconds) seconds", bundle: bundle))
    }

    static func jobEveryHours(_ hours: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "job.every.hours", defaultValue: "Every \(hours) hours", bundle: bundle))
    }

    static func jobEveryMinutes(_ minutes: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "job.every.minutes", defaultValue: "Every \(minutes) minutes", bundle: bundle))
    }

    static func jobTomorrowAt(_ time: String) -> String {
        String(localized: LocalizedStringResource("job.tomorrowAt", defaultValue: "Tomorrow, \(time)", bundle: bundle))
    }

    static func jobDayTime(_ day: String, _ time: String) -> String {
        String(localized: LocalizedStringResource("job.dayTime", defaultValue: "\(day), \(time)", bundle: bundle))
    }
}
