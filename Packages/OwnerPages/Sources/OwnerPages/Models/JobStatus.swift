import Foundation
import MarfaAPI

/// What a housekeeping job's last run left, as the Jobs page shows it.
enum JobStatus: Hashable, Sendable {
    case running
    case succeeded
    case failed
    case held
    case notRun
    /// An outcome this build does not know, shown as the server names it.
    case other(String)

    init(_ job: HousekeepingJob) {
        if job.runningSince != nil {
            self = .running
            return
        }
        switch job.lastOutcome {
        case nil: self = .notRun
        case .succeeded?: self = .succeeded
        case .failed?: self = .failed
        case .held?: self = .held
        case .other(let name)?: self = .other(name)
        }
    }

    /// Whether the status is drawn with a dot in colour: only a status that needs the owner, or a run in progress.
    var isMarked: Bool {
        switch self {
        case .running, .failed, .held: true
        case .succeeded, .notRun, .other: false
        }
    }

    var words: String {
        switch self {
        case .running: Words.jobStatusRunning.string
        case .succeeded: Words.jobStatusSucceeded.string
        case .failed: Words.jobStatusFailed.string
        case .held: Words.jobStatusHeld.string
        case .notRun: Words.jobStatusNotRun.string
        case .other(let name): name
        }
    }
}

/// The words for a housekeeping job: its title, how often it runs, and when it last ran or runs next.
enum JobWords {
    /// The job's title, or its wire name for a job this build has no title for.
    static func title(_ name: String) -> String {
        switch name {
        case "enrichment-sweep": Words.jobEnrichmentSweep.string
        case "feed-expiry": Words.jobFeedExpiry.string
        case "trash-purge": Words.jobTrashPurge.string
        case "version-thinning": Words.jobVersionThinning.string
        case "table-row-cleanup": Words.jobTableRowCleanup.string
        case "bulk-action-gc": Words.jobBulkActionGC.string
        case "blob-replicate": Words.jobBlobReplicate.string
        case "blob-integrity": Words.jobBlobIntegrity.string
        case "blob-orphans": Words.jobBlobOrphans.string
        case "backup": Words.jobBackup.string
        case "event-log-cleanup": Words.jobEventLogCleanup.string
        case "audit-cleanup": Words.jobAuditCleanup.string
        case "inbound-delivery-cleanup": Words.jobInboundDeliveryCleanup.string
        case "credential-cleanup": Words.jobCredentialCleanup.string
        case "transfer-cleanup": Words.jobTransferCleanup.string
        case "attention-check": Words.jobAttentionCheck.string
        case "heartbeat": Words.jobHeartbeat.string
        case "release-check": Words.jobReleaseCheck.string
        default: name
        }
    }

    /// "Every hour", "Every 5 minutes" and so on, for an interval in seconds.
    static func every(seconds: Int64) -> String {
        switch seconds {
        case 60: Words.jobEveryMinute.string
        case 3_600: Words.jobEveryHour.string
        case 86_400: Words.jobEveryDay.string
        case _ where seconds < 60: Words.jobEverySeconds(Int(seconds))
        case _ where seconds % 3_600 == 0: Words.jobEveryHours(Int(seconds / 3_600))
        case _ where seconds % 60 == 0: Words.jobEveryMinutes(Int(seconds / 60))
        default: Words.jobEverySeconds(Int(seconds))
        }
    }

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
