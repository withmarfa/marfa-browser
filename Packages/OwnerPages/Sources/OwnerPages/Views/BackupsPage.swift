import AppKit
import AuthenticationServices
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI
import UniformTypeIdentifiers

/// Where the Marfa's backups go, the backups it keeps, and the archive the owner keeps or restores by hand.
///
/// A restore, of a backup or an archive, runs only after the owner agreed to it here and confirmed it is them; it adds
/// what the Marfa lacks and changes nothing it holds, and its report shows when it ends.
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
            surface: surface, page: .backups, width: .yourMarfa,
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
        } message: { _ in
            Text(Words.backupsRestoreMessage.string)
        }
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
            Text(Words.backupsRestoreMessage.string)
        }
        .sheet(isPresented: Binding(get: { backups.restored != nil }, set: { if !$0 { backups.closeReport() } })) {
            if let report = backups.restored {
                RestoreReportSheet(report: report) { backups.closeReport() }
            }
        }
    }

    private var head: some View {
        let backups = surface.models.backups
        return MarfaHead(Text(Words.sectionBackups.string)) {
            CommandButton(.standard, action: { Task { await backups.backUpNow() } }) {
                Text(backups.work == .backingUp ? Words.backupsBackingUp.string : Words.backupsBackUpNow.string)
            }
            .disabled(backups.work != nil || BackupDestination.of(surface.models.settings) == nil)
            .ownerWriteControl(needs: .backupsManage)
        }
    }

    // MARK: Where they go

    private var whereTheyGo: some View {
        let backups = surface.models.backups
        let settings = surface.models.settings
        let destination = BackupDestination.of(settings)
        return SurfaceSection(Text(Words.backupsWhereTheyGo.string), caption: outcome(backups)) {
            switch destination {
            case .folder(let path):
                SurfaceRow(Text(Words.backupsFolder.string)) {
                    RowDetail(Text(verbatim: path), cutsInMiddle: true)
                } trailing: {
                    EmptyView()
                }
            case .bucket(let bucket):
                SurfaceRow(Text(Words.backupsBucket.string)) {
                    RowDetail(Text(verbatim: bucket), cutsInMiddle: true)
                } trailing: {
                    EmptyView()
                }
            case nil:
                SurfaceRow(Text(Words.backupsNowhere.string), detail: Text(Words.backupsNowhereDetail.string))
            }
            if destination != nil, let interval = BackupDestination.interval(settings) {
                BackUpEveryRow(settings: settings, interval: interval)
            }
        }
    }

    /// What the last act on the page did or why it was not done, under the place backups go.
    private func outcome(_ backups: BackupsModel) -> Text? {
        if let problem = backups.problem {
            return Text(verbatim: problem.message).foregroundStyle(DesignColor.needsYou)
        }
        if let run = backups.lastRun {
            let took = Words.tookBackup(run.backup.size.formatted(.byteCount(style: .file)))
            return run.blobsLost.isEmpty
                ? Text(verbatim: took)
                : Text(verbatim: "\(took) \(Words.backupsFilesLost.string)").foregroundStyle(DesignColor.needsYou)
        }
        if let exported = backups.exported {
            return Text(
                verbatim: Words.archiveExported(
                    exported.bytes.formatted(.byteCount(style: .file)), exported.file.lastPathComponent))
        }
        return nil
    }

    // MARK: The backups

    @ViewBuilder private var list: some View {
        let backups = surface.models.backups
        if backups.backups.isEmpty {
            if BackupDestination.of(surface.models.settings) != nil {
                EmptyState(
                    Text(Words.backupsEmpty.string), detail: Text(Words.backupsEmptyDetail.string),
                    actionTitle: Text(Words.backupsBackUpNow.string), actionSymbol: nil,
                    onAction: { Task { await backups.backUpNow() } }
                )
                .ownerWriteControl(needs: .backupsManage)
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
                    actionsWidth: PartSize.tableActions,
                    title: { Text(verbatim: Words.moment($0.backup.createdAt)) },
                    cell: { line, _ in Text(verbatim: line.backup.size.formatted(.byteCount(style: .file))) },
                    actions: { line in
                        CommandButton(.plain, role: .destructive, isSmall: true) {
                            restoring = line.backup
                        } label: {
                            Text(
                                backups.work == .restoring(line.backup.name)
                                    ? Words.backupsRestoring.string : Words.backupsRestore.string)
                        }
                        .disabled(backups.work != nil)
                        .ownerWriteControl(needs: .backupsManage)
                    })
            }
        }
    }

    // MARK: Archives

    private var archives: some View {
        let backups = surface.models.backups
        return SurfaceSection(Text(Words.backupsArchives.string)) {
            SurfaceRow(
                Text(Words.backupsExportTitle.string), detail: Text(Words.backupsExportDetail.string)
            ) {
                CommandButton(.standard, isSmall: true, action: { Task { await chooseAndExport() } }) {
                    Text(backups.work == .exporting ? Words.backupsExporting.string : Words.backupsExport.string)
                }
                .disabled(backups.work != nil)
                .ownerWriteControl()
            }
            SurfaceRow(
                Text(Words.backupsRestoreArchiveTitle.string), detail: Text(Words.backupsRestoreArchiveDetail.string)
            ) {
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
            let saved = await settings.change { $0.set(.backupIntervalSeconds, to: seconds) }
            sent = nil
            if !saved { refused = settings.problem?.message }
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
            if !report.blobsMissing.isEmpty {
                note(Words.backupsReportFilesMissing.string)
            }
            let secrets = report.secretsToSet + report.connectorSecretsToSet.map { "\($0.plugin) \($0.name)" }
            if !secrets.isEmpty {
                note(Words.backupsReportSecrets.string, list: secrets)
            }
            if !report.notRestored.isEmpty {
                note(Words.backupsReportNotRestored.string, list: report.notRestored.map(\.message))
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
