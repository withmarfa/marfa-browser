import AppKit
import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI
import UniformTypeIdentifiers

/// Where the Marfa's backups go, the backups it keeps, and the archive the owner keeps or restores by hand.
///
/// A restore, of a backup or an archive, runs only after the owner agreed to it here and confirmed it is them; it adds
/// what the Marfa lacks and changes nothing it holds, and its report shows when it ends. Why an act was not done shows
/// under the row or section it was done on.
struct BackupsPage: View {
    let surface: OwnerSurface
    @State private var restoring: BackupSummary?
    @State private var restoringArchive: URL?
    // periphery:ignore - read and written through `$selection` by `OwnerTable`
    @State private var selection: String?
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        let backups = surface.models.backups
        OwnerPageView(
            surface: surface, page: .backups,
            hasContent: backups.load == .loaded || !backups.backups.isEmpty,
            load: backups.load, reload: reload
        ) {
            head
        } content: {
            whereTheyGo
            list
            archives
        }
        .alert(
            restoring.map { Words.backupRestoreTitle(Words.when($0.createdAt)) } ?? "",
            isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
            presenting: restoring
        ) { backup in
            Button(Words.backupsCancel.string, role: .cancel) {}
            Button(Words.backupsRestore.string, role: .destructive) {
                Task { await backups.restore(backup, confirmingWith: session) }
            }
        } message: { backup in
            Text(Self.restoreMessage(for: backup, in: backups))
        }
        .dialogPreventsAppTermination(false)
        .alert(
            restoringArchive.map { Words.archiveRestoreTitle($0.lastPathComponent) } ?? "",
            isPresented: Binding(get: { restoringArchive != nil }, set: { if !$0 { restoringArchive = nil } }),
            presenting: restoringArchive
        ) { file in
            Button(Words.backupsCancel.string, role: .cancel) {}
            Button(Words.backupsRestore.string, role: .destructive) {
                Task { await backups.restoreArchive(from: file, confirmingWith: session) }
            }
        } message: { _ in
            Text(Words.backupsRestoreArchiveMessage.string)
        }
        .dialogPreventsAppTermination(false)
        .sheet(isPresented: Binding(get: { backups.restored != nil }, set: { if !$0 { backups.closeReport() } })) {
            if let report = backups.restored {
                RestoreReportSheet(report: report) { backups.closeReport() }
            }
        }
    }

    /// What the restore alert says for `backup`: that another Marfa took it, when one did.
    static func restoreMessage(for backup: BackupSummary, in backups: BackupsModel) -> String {
        backups.isFromAnotherMarfa(backup)
            ? Words.backupsRestoreFromAnotherMessage.string : Words.backupsRestoreMessage.string
    }

    private var head: some View {
        let backups = surface.models.backups
        return MarfaHead(Text(Words.sectionBackups.string)) {
            CommandButton(.standard, action: { Task { await backups.backUpNow() } }) {
                Text(backups.work == .backingUp ? Words.backupsBackingUp.string : Words.backupsBackUpNow.string)
            }
            .disabled(backups.work != nil || !BackupPlace.of(surface.models.settings).allowsBackUpNow)
            .ownerWriteControl(needs: .backupsManage)
        }
    }

    // MARK: Where they go

    private var whereTheyGo: some View {
        let backups = surface.models.backups
        let settings = surface.models.settings
        let place = BackupPlace.of(settings)
        return SurfaceSection(Text(Words.backupsWhereTheyGo.string), caption: outcome(backups)) {
            switch place {
            case .set(.folder(let path)):
                SurfaceRow(Text(Words.backupsFolder.string)) {
                    RowDetail(Text(verbatim: path), cutsInMiddle: true)
                } trailing: {
                    EmptyView()
                }
            case .set(.bucket(let bucket)):
                SurfaceRow(Text(Words.backupsBucket.string)) {
                    RowDetail(Text(verbatim: bucket), cutsInMiddle: true)
                } trailing: {
                    EmptyView()
                }
            case .nowhere:
                SurfaceRow(Text(Words.backupsNowhere.string), detail: Text(Words.backupsNowhereDetail.string)) {
                    CommandButton(isSmall: true) {
                        surface.navigation.go(to: .yourMarfa(.settings))
                    } label: {
                        Text(Words.backupsShowSettings.string)
                    }
                }
            case .notKnown(let failure):
                SurfaceRow(Text(Words.backupsWhereUnknown.string)) {
                    if let failure {
                        RowDetail(Text(verbatim: failure.message), tone: .needsYou)
                    }
                } trailing: {
                    EmptyView()
                }
            }
            if case .set = place, let interval = BackupDestination.interval(settings) {
                BackUpEveryRow(settings: settings, interval: interval)
            }
        }
    }

    /// What the last Back Up Now did or why it was not done, under the place backups go.
    private func outcome(_ backups: BackupsModel) -> Text? {
        if let problem = backups.problem(of: .backingUp) {
            return Text(verbatim: problem.message).foregroundStyle(DesignColor.needsYou)
        }
        if let run = backups.lastRun {
            let took = Words.tookBackup(run.backup.size.formatted(.byteCount(style: .file)))
            return run.blobsLost.isEmpty
                ? Text(verbatim: took)
                : Text(verbatim: "\(took) \(Words.backupsFilesLost.string)").foregroundStyle(DesignColor.needsYou)
        }
        return nil
    }

    // MARK: The backups

    @ViewBuilder private var list: some View {
        let backups = surface.models.backups
        if backups.backups.isEmpty {
            if !backups.hasNoDestination, BackupPlace.of(surface.models.settings) != .nowhere {
                EmptyState(Text(Words.backupsEmpty.string), detail: Text(Words.backupsEmptyDetail.string))
            }
        } else {
            SurfaceSection(Text(Words.backupsList.string), caption: Text(Words.backupsCaption.string), grouped: false) {
                OwnerTable(
                    nameTitle: Text(Words.backupsTaken.string),
                    columns: [
                        OwnerColumn(
                            Text(Words.backupsSize.string), width: 100, priority: 1, kind: .numeric,
                            alignsTrailing: true)
                    ],
                    rows: backups.backups.map(BackupLine.init), selection: $selection,
                    actionRoom: .reserved(PartSize.tableActions),
                    title: { line in
                        VStack(alignment: .leading, spacing: Spacing.tight) {
                            Text(verbatim: Words.moment(line.backup.createdAt))
                            if backups.isFromAnotherMarfa(line.backup) {
                                RowDetail(Text(Words.backupsFromAnother.string))
                            }
                        }
                    },
                    cell: { line, _ in Text(verbatim: line.backup.size.formatted(.byteCount(style: .file))) },
                    actions: { line in
                        CommandButton(role: .destructive, isSmall: true) {
                            restoring = line.backup
                        } label: {
                            Text(
                                backups.work == .restoring(line.backup.name)
                                    ? Words.backupsRestoring.string : Words.backupsRestore.string)
                        }
                        .disabled(backups.work != nil)
                        .ownerWriteControl(needs: .backupsManage)
                    })
                if let refused = refusedRestore(backups) {
                    RowDetail(Text(verbatim: refused), tone: .needsYou)
                        .padding(.horizontal, Spacing.textEdge)
                }
            }
        }
    }

    /// Why the last restore of a backup was not done.
    private func refusedRestore(_ backups: BackupsModel) -> String? {
        guard case .restoring? = backups.problemAct else { return nil }
        return backups.problem?.message
    }

    // MARK: Archives

    private var archives: some View {
        let backups = surface.models.backups
        return SurfaceSection(Text(Words.backupsArchives.string)) {
            SurfaceRow(Text(Words.backupsExportTitle.string)) {
                RowDetail(Text(Words.backupsExportDetail.string))
                if let problem = backups.problem(of: .exporting) {
                    RowDetail(Text(verbatim: problem.message), tone: .needsYou)
                } else if let exported = backups.exported {
                    RowDetail(
                        Text(
                            verbatim: Words.archiveExported(
                                exported.bytes.formatted(.byteCount(style: .file)), exported.file.lastPathComponent)))
                } else if let kept = backups.keptApart {
                    RowDetail(Text(verbatim: Words.archiveKeptApart(kept)), tone: .needsYou)
                }
            } trailing: {
                CommandButton(.standard, isSmall: true, action: { Task { await chooseAndExport() } }) {
                    Text(backups.work == .exporting ? Words.backupsExporting.string : Words.backupsExport.string)
                }
                .disabled(backups.work != nil)
                .ownerWriteControl()
            }
            SurfaceRow(Text(Words.backupsRestoreArchiveTitle.string)) {
                RowDetail(Text(Words.backupsRestoreArchiveDetail.string))
                if let problem = backups.problem(of: .restoringArchive) {
                    RowDetail(Text(verbatim: problem.message), tone: .needsYou)
                }
            } trailing: {
                CommandButton(.standard, isSmall: true, action: { Task { await chooseArchive() } }) {
                    Text(
                        backups.work == .restoringArchive
                            ? Words.backupsRestoring.string : Words.backupsRestoreArchive.string)
                }
                .disabled(backups.work != nil)
                .ownerWriteControl(needs: .backupsManage)
            }
        }
    }

    private static var archiveTypes: [UTType] { UTType(filenameExtension: "tar").map { [$0] } ?? [] }

    private func chooseAndExport() async {
        let panel = NSSavePanel()
        let day = Date.now.formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = "\(surface.instanceHost) \(day).tar"
        panel.allowedContentTypes = Self.archiveTypes
        panel.canCreateDirectories = true
        guard await panel.begin() == .OK, let file = panel.url else { return }
        await surface.models.backups.exportArchive(to: file)
    }

    private func chooseArchive() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = Self.archiveTypes
        guard await panel.begin() == .OK, let file = panel.url else { return }
        restoringArchive = file
    }

    /// Reads the backups, and the settings that say where they go.
    private func reload() async {
        await surface.models.backups.reload()
        await surface.models.settings.reload()
    }
}

/// A backup as a row of the table.
private struct BackupLine: Identifiable {
    let backup: BackupSummary
    var id: String { "\(backup.instanceID)/\(backup.name)" }
}

/// The pop-up for how often the Marfa backs up.
///
/// It shows the value sent until the Marfa answers; a refused change goes back to what the Marfa holds and says why under
/// the row.
private struct BackUpEveryRow: View {
    let settings: SettingsModel
    /// What the Marfa holds, in seconds.
    let interval: Int
    @State private var sent: Int?
    @State private var refused: String?
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        let shown = sent ?? interval
        SurfaceRow(Text(Words.backupsBackUp.string), detail: refused.map { Text(verbatim: $0) }) {
            PopUp(Text(Words.backupsBackUp.string), selection: Binding(get: { shown }, set: { send($0) })) {
                ForEach(Self.choices(holding: interval), id: \.self) { seconds in
                    Text(verbatim: Self.words(seconds)).tag(seconds)
                }
            }
            .disabled(sent != nil)
            .ownerWriteControl(needs: .configManage)
        }
    }

    /// The choices, with what the Marfa holds among them when it is none of the usual ones.
    static func choices(holding interval: Int) -> [Int] {
        BackupDestination.intervals.contains(interval)
            ? BackupDestination.intervals : [interval] + BackupDestination.intervals
    }

    static func words(_ seconds: Int) -> String {
        switch seconds {
        case 0: Words.backupsNever.string
        case 3600: Words.backupsEveryHour.string
        case 21_600: Words.backupsEverySixHours.string
        case 86_400: Words.backupsEveryDay.string
        default:
            Words.backupEvery(
                Duration.seconds(seconds).formatted(.units(allowed: [.days, .hours, .minutes, .seconds], width: .wide)))
        }
    }

    private func send(_ seconds: Int) {
        guard seconds != interval else { return }
        sent = seconds
        refused = nil
        Task {
            let failure = await settings.change(confirmingWith: session) { $0.set(.backupIntervalSeconds, to: seconds) }
            sent = nil
            refused = failure?.message
        }
    }
}

/// What a restore added, and what the owner must do after it.
struct RestoreReportSheet: View {
    let report: RestoreReport
    let done: () -> Void

    var body: some View {
        SheetForm(Text(Words.backupsReportTitle.string)) {
            let counts = Self.counts(of: report)
            if counts.isEmpty {
                Text(Words.backupsReportNothing.string)
                    .textStyle(.body)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                SurfaceGroup {
                    ForEach(counts, id: \.words) { count in
                        SurfaceRow(Text(verbatim: count.words)) {
                            Text(verbatim: count.value.formatted())
                                .textStyle(.body)
                                .monospacedDigit()
                                .foregroundStyle(DesignColor.textSecondary)
                        }
                    }
                }
            }
            ForEach(Self.notes(of: report), id: \.words) { note in
                self.note(note.words, list: note.lines)
            }
        } foot: {
            CommandButton(.main, action: { done() }) {
                Text(Words.backupsDone.string)
            }
            .keyboardShortcut(.defaultAction)
        }
    }

    private func note(_ words: String, list: [String] = []) -> some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            Text(verbatim: words)
                .textStyle(.callout)
                .foregroundStyle(DesignColor.needsYou)
            ForEach(list, id: \.self) { line in
                Text(verbatim: line)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What the owner reads or does after the restore, each with the lines it names, in the order the sheet shows them.
    static func notes(of report: RestoreReport) -> [(words: String, lines: [String])] {
        let secrets = report.secretsToSet + report.connectorSecretsToSet.map { "\($0.plugin) \($0.name)" }
        return [
            (Words.backupsReportFilesMissing.string, [], !report.blobsMissing.isEmpty),
            (Words.backupsReportSecrets.string, secrets, !secrets.isEmpty),
            (
                Words.backupsReportTypesWithoutWriter.string, report.typesWithoutWriter,
                !report.typesWithoutWriter.isEmpty
            ),
            (Words.backupsReportNotRestored.string, report.notRestored.map(\.message), !report.notRestored.isEmpty),
            (
                Words.backupsReportPrevious.string, report.previousInstance.map { [$0.message] } ?? [],
                report.previousInstance.map { !$0.message.isEmpty } ?? false
            ),
        ].filter(\.2).map { (words: $0.0, lines: $0.1) }
    }

    /// The counts above zero, each with its words.
    static func counts(of report: RestoreReport) -> [(words: String, value: Int)] {
        [
            (Words.backupsReportItems.string, report.imported),
            (Words.backupsReportDuplicates.string, report.duplicates),
            (Words.backupsReportFiles.string, report.blobsImported),
            (Words.backupsReportLinks.string, report.edgesImported),
            (Words.backupsReportTypes.string, report.typesRegistered),
            (Words.backupsReportPlugins.string, report.pluginsAdded),
            (Words.backupsReportSettings.string, report.settingsAdded),
        ].filter { $0.1 > 0 }.map { (words: $0.0, value: $0.1) }
    }
}
