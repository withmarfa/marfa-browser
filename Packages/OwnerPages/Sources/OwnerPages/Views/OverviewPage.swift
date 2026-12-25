import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The Overview of the owner's Marfa: what needs the owner, the release it runs and whether it can update, how the copy
/// syncs, what the Marfa holds, and its last backup.
struct OverviewPage: View {
    let surface: OwnerSurface

    var body: some View {
        let overview = surface.models.overview
        OwnerPageView(
            surface: surface, page: .account, hasContent: overview.overview != nil,
            load: overview.load, reload: reload
        ) {
            head
        } content: {
            needsYou
            marfa
            sync
            usage
            backups
        }
    }

    private var head: some View {
        let overview = surface.models.overview
        var facts = [Text(verbatim: surface.instanceHost)]
        if let version = overview.overview?.version {
            facts.append(Text(verbatim: Words.release(version)))
        }
        return MarfaHead(
            Text(verbatim: overview.name ?? Words.sectionOverview.string), facts: facts,
            leading: { MarfaMark() }, controls: { EmptyView() })
    }

    // MARK: Needs You

    private var needsYou: some View {
        let overview = surface.models.overview
        let count = overview.needsAttention.count
        return SurfaceSection(
            Text(Words.overviewNeedsYou.string), count: count > 0 ? Text(verbatim: String(count)) : nil,
            caption: overview.failures[.attention].map { Text(verbatim: $0.message(keepingDraft: false)) }
        ) {
            if overview.needsAttention.isEmpty {
                SurfaceRow(Text(Words.overviewNothingNeeds.string))
            }
            ForEach(overview.needsAttention, id: \.id) { item in
                SurfaceRow(Text(verbatim: item.title), detail: Text(marfaWords: item.description)) {
                    if let section = Self.section(for: item.kind) {
                        CommandButton(isSmall: true) {
                            surface.navigation.go(to: .yourMarfa(section))
                        } label: {
                            Text(Words.actionShow.string)
                        }
                    }
                }
                // The Marfa's own description can run long; the row keeps to two lines and the tip holds the rest.
                .lineLimit(2)
                .help(Text(marfaWords: item.description))
                .contextMenu {
                    Button(Words.actionDismiss.string) { overview.dismiss(item) }
                }
            }
        }
    }

    /// The section of Your Marfa where an item of this kind is looked at, or `nil` where none is.
    static func section(for kind: AttentionKind) -> YourMarfaSection? {
        switch kind {
        case .connector: .plugins
        case .key: .keys
        case .backup: .backups
        case .job, .clock: .jobs
        case .folder: .folders
        case .webhook: .webhooks
        case .setting: .settings
        case .health, .fault, .unavailable, .other: nil
        }
    }

    // MARK: Marfa

    private var marfa: some View {
        let overview = surface.models.overview
        let update = overview.update
        let release = update?.release ?? overview.overview?.version
        return SurfaceSection(
            Text(Words.overviewMarfa.string),
            caption: overview.failures[.update].map { Text(verbatim: $0.message(keepingDraft: false)) }
        ) {
            SurfaceRow(
                Text(verbatim: release.map(Words.release) ?? Words.overviewMarfa.string),
                detail: Text(verbatim: updateLine(update))
            ) {
                HStack(spacing: Spacing.step8) {
                    if let state = update?.progress.state, state != .idle {
                        RowStatus(Text(Words.overviewUpdating.string), tone: .working)
                    }
                    CommandButton(isSmall: true) {
                        Task { await overview.checkForUpdates() }
                    } label: {
                        Text(Words.actionCheckForUpdates.string)
                    }
                    .ownerWriteControl(needs: .instanceRead)
                    if overview.updateAvailable {
                        CommandButton(.main, isSmall: true) {
                            Task { await overview.startUpdate() }
                        } label: {
                            Text(Words.actionUpdate.string)
                        }
                        .ownerWriteControl(needs: .instanceMaintain)
                    }
                }
            }
        }
    }

    /// The line under the release: what the last check found, or that it has not run.
    ///
    /// It also says when the last update that succeeded finished.
    private func updateLine(_ update: UpdateStatus?) -> String {
        guard let update else { return Words.overviewNotChecked.string }
        var line: String
        if update.checkError != nil {
            line = Words.overviewCheckFailed.string
        } else if update.isAvailable, let latest = update.latest {
            line = Words.updateAvailable(latest.release)
        } else if let checked = update.checkedAt {
            line = Words.checked(Words.when(checked))
        } else {
            line = Words.overviewNotChecked.string
        }
        if let last = update.last, last.outcome == .succeeded {
            line += " " + Words.lastUpdated(Words.longDay(last.finishedAt))
        }
        return line
    }

    // MARK: Sync

    private var sync: some View {
        let status = surface.sync
        let caught = status.lastCaughtUp.map { Words.updated(Words.when($0)) } ?? Words.overviewNeverSynced.string
        return SurfaceSection(Text(Words.overviewSync.string)) {
            SurfaceRow(Text(verbatim: caught), detail: Text(verbatim: unsentLine(status.unsentCount))) {
                CommandButton(isSmall: true) {
                    Task { await status.catchUpNow() }
                } label: {
                    Text(Words.actionSyncNow.string)
                }
                .ownerWriteControl()
            }
        }
    }

    private func unsentLine(_ count: Int) -> String {
        switch count {
        case 0: Words.overviewNothingWaiting.string
        case 1: Words.overviewWaitingOne.string
        default: Words.waiting(count)
        }
    }

    // MARK: Usage

    @ViewBuilder private var usage: some View {
        let overview = surface.models.overview
        let figures = Self.figures(usage: overview.usage, items: surface.models.health.metrics?.itemCount)
        let failure = overview.failures[.usage]
        if Self.showsUsage(figures: figures, failed: failure != nil) {
            SurfaceSection(
                Text(Words.usageTitle.string),
                caption: failure.map { Text(verbatim: $0.message(keepingDraft: false)) },
                action: Text(Words.actionShowStorage.string),
                onAction: { surface.navigation.go(to: .yourMarfa(.storage)) },
                grouped: false,
                content: {
                    if !figures.isEmpty { UsageMeter(figures: figures, parts: Self.parts(usage: overview.usage)) }
                })
        }
    }

    /// Whether Usage shows: once it has a figure to show, or the reason it has none.
    static func showsUsage(figures: [UsageFigure], failed: Bool) -> Bool { !figures.isEmpty || failed }

    static func figures(usage: StorageUsage?, items: Int?) -> [UsageFigure] {
        var figures: [UsageFigure] = []
        if let items {
            figures.append(UsageFigure(label: Words.usageItems.string, value: items.formatted()))
        }
        if let usage {
            figures.append(
                UsageFigure(
                    label: Words.usageFiles.string, value: usage.files.bytes.formatted(.byteCount(style: .file)),
                    note: Words.fileCount(usage.files.count)))
            if let free = usage.freeBytes {
                figures.append(
                    UsageFigure(
                        label: Words.usageFreeSpace.string, value: free.formatted(.byteCount(style: .file)),
                        note: usage.diskSizeBytes.map { Words.ofTotal($0.formatted(.byteCount(style: .file))) }))
            }
        }
        return figures
    }

    static func parts(usage: StorageUsage?) -> [UsagePart] {
        guard let usage, let disk = usage.diskSizeBytes, disk > 0 else { return [] }
        let kinds = usage.filesByKind
        func part(_ label: String, _ use: StorageUsage.FileUsage, _ family: TypeFamily) -> UsagePart {
            UsagePart(
                label: label, value: use.bytes.formatted(.byteCount(style: .file)),
                share: Double(use.bytes) / Double(disk), family: family)
        }
        return [
            part(Words.usagePictures.string, kinds.pictures, .gold),
            part(Words.usageAudioVideo.string, kinds.audioAndVideo, .sky),
            part(Words.usagePDFs.string, kinds.pdfs, .clay),
            part(Words.usageOther.string, kinds.other, .violet),
        ]
    }

    // MARK: Backups

    private var backups: some View {
        let backups = surface.models.backups
        let latest = backups.backups.max { $0.createdAt < $1.createdAt }
        return SurfaceSection(
            Text(Words.overviewBackups.string),
            action: Text(Words.actionShowBackups.string),
            onAction: { surface.navigation.go(to: .yourMarfa(.backups)) },
            content: {
                SurfaceRow(
                    Text(
                        verbatim: latest.map { Words.lastBackup(Words.when($0.createdAt)) }
                            ?? Words.overviewNoBackups.string))
            })
    }

    // MARK: Reading

    /// Reads what the Overview shows, each part on its own, so a part that fails does not hide the rest.
    private func reload() async {
        await surface.models.overview.reload()
        await surface.models.health.reload()
        await surface.models.backups.reload()
        await surface.models.folders.reload()
    }
}
