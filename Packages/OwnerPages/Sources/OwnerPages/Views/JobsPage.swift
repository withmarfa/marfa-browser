import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The housekeeping jobs the Marfa runs on their own schedules: each one's last outcome and next run, and Run Now.
struct JobsPage: View {
    let surface: OwnerSurface
    // periphery:ignore - the table reads and writes it through $selection, which Periphery does not follow
    @State private var selection: String?
    @State private var confirmingClock = false

    var body: some View {
        let health = surface.models.health
        OwnerPageView(
            surface: surface, page: .housekeeping, width: .yourMarfaWide, hasContent: health.metrics != nil,
            load: health.load, reload: reload
        ) {
            head
        } content: {
            table
            caption
        }
        .alert(Words.confirmClockTitle.string, isPresented: $confirmingClock) {
            Button(Words.actionConfirmClock.string) { Task { await health.confirmClock() } }
            Button(BrowserDesign.Words.cancel.string, role: .cancel) {}
        } message: {
            Text(Words.confirmClockMessage.string)
        }
        .dialogPreventsAppTermination(false)
    }

    private var head: some View {
        let count = surface.models.health.jobs.count
        return MarfaHead(
            Text(Words.sectionJobs.string),
            count: count > 0 ? Text(verbatim: String(count)) : nil,
            lead: Text(Words.jobsDescription.string)
        ) {
            EmptyView()
        }
    }

    private var table: some View {
        let health = surface.models.health
        return OwnerTable(
            nameTitle: Text(Words.jobsColumnJob.string),
            columns: [
                OwnerColumn(Text(Words.jobsColumnName.string), width: 190, priority: 2),
                OwnerColumn(Text(Words.jobsColumnRuns.string), width: ColumnWidth.access, priority: 1),
                OwnerColumn(Text(Words.jobsColumnLastRun.string), width: ColumnWidth.date, priority: 3, kind: .numeric),
                OwnerColumn(Text(Words.jobsColumnOutcome.string), width: ColumnWidth.narrowValue, priority: 4),
                OwnerColumn(Text(Words.jobsColumnNextRun.string), width: ColumnWidth.date, priority: 3, kind: .numeric),
            ],
            rows: health.jobs,
            selection: $selection,
            // Run Now shows over Next Run on the row under the pointer or selected, so no room is kept for it.
            actionRoom: .overLastColumn,
            nameMinimum: PartSize.shortNameMinimum,
            title: { Text(verbatim: JobWords.title($0.name)) },
            cell: { job, index in
                switch index {
                case 0: Text(verbatim: job.name)
                case 1: Text(verbatim: JobWords.every(seconds: job.interval.components.seconds))
                case 2: Text(verbatim: job.lastStartedAt.map { OwnerTime.tableWhen($0) } ?? Words.jobNever.string)
                case 3: Self.outcome(job)
                default: Text(verbatim: OwnerTime.tableWhen(job.nextRunAt))
                }
            },
            actions: { job in
                CommandButton(isSmall: true) {
                    Task { await health.run(job) }
                } label: {
                    Text(Words.actionRunNow.string)
                }
                .disabled(health.running != nil)
                .ownerWriteControl(needs: .instanceMaintain)
            })
    }

    /// The outcome's words, with a dot in colour only for a status that needs the owner or is running.
    static func outcome(_ job: HousekeepingJob) -> Text {
        let status = JobStatus(job)
        let words = Text(verbatim: status.words)
        guard status.isMarked else { return words }
        // Running takes the app's accent; anything that needs the owner takes its own colour.
        let colour: AnyShapeStyle =
            status == .running ? AnyShapeStyle(AccentStyle.accent) : AnyShapeStyle(DesignColor.needsYou)
        let dot = Text(Image(systemName: Symbol.statusDot.rawValue)).foregroundStyle(colour)
        return Text("\(dot) \(words)")
    }

    /// What the table's held jobs mean, the one clock action the page offers, and any problem the last read or run had.
    @ViewBuilder private var caption: some View {
        let health = surface.models.health
        let held = health.jobs.contains { JobStatus($0) == .held }
        VStack(alignment: .leading, spacing: Spacing.step8) {
            if let problem = health.problem {
                Text(verbatim: problem.message(keepingDraft: false))
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
            }
            Text(Words.jobsHeldCaption.string)
                .textStyle(.callout)
                .foregroundStyle(DesignColor.textSecondary)
            if held {
                CommandButton(isSmall: true) {
                    confirmingClock = true
                } label: {
                    Text(Words.actionConfirmClock.string)
                }
                .ownerWriteControl(needs: .instanceMaintain)
            }
        }
        .padding(.horizontal, Spacing.textEdge)
    }

    private func reload() async {
        await surface.models.health.reload()
    }
}
