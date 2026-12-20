import AuthenticationServices
import BrowserCore
import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// Where the Marfa keeps its files, how much it uses, and the files nothing refers to.
struct StoragePage: View {
    let surface: OwnerSurface

    var body: some View {
        let files = surface.models.fileStores
        OwnerPageView(
            surface: surface, page: .fileStorage, hasContent: files.stores != nil,
            load: files.load, reload: reload
        ) {
            head
        } content: {
            usage
            whereKept
            unused
        }
    }

    private var head: some View {
        MarfaHead(Text(Words.sectionStorage.string)) { EmptyView() }
    }

    // MARK: Usage

    private var usage: some View {
        let files = surface.models.fileStores
        let memory = surface.models.health.metrics?.process.memoryBytes
        return SurfaceSection(
            Text(Words.usageTitle.string),
            caption: files.usageProblem.map { Text(verbatim: $0.message(keepingDraft: false)) },
            grouped: false
        ) {
            UsageMeter(
                figures: Self.figures(usage: files.usage, memory: memory),
                parts: OverviewPage.parts(usage: files.usage))
        }
    }

    static func figures(usage: StorageUsage?, memory: Int64?) -> [UsageFigure] {
        var figures: [UsageFigure] = []
        if let usage {
            figures.append(
                UsageFigure(
                    label: Words.usageFiles.string, value: usage.files.bytes.formatted(.byteCount(style: .file)),
                    note: Words.fileCount(usage.files.count)))
            if let database = usage.databaseBytes {
                figures.append(
                    UsageFigure(
                        label: Words.usageDatabase.string, value: database.formatted(.byteCount(style: .file))))
            }
            if let free = usage.freeBytes {
                figures.append(
                    UsageFigure(
                        label: Words.usageFreeSpace.string, value: free.formatted(.byteCount(style: .file)),
                        note: usage.diskSizeBytes.map { Words.ofTotal($0.formatted(.byteCount(style: .file))) }))
            }
        }
        if let memory {
            figures.append(
                UsageFigure(
                    label: Words.usageMemory.string, value: memory.formatted(.byteCount(style: .file))))
        }
        return figures
    }

    // MARK: Where files are kept

    private var whereKept: some View {
        let files = surface.models.fileStores
        return SurfaceSection(Text(Words.storageWhereKept.string), caption: Text(Words.storageCopyCaption.string)) {
            if let stores = files.stores {
                ForEach(stores.stores, id: \.id) { store in
                    SurfaceRow(Text(verbatim: Self.kindName(store.kind)), detail: Text(verbatim: store.locator)) {
                        RowTile(.server)
                    } trailing: {
                        storeStatus(store)
                    }
                }
                SurfaceRow(Text(Words.storageMinCopies.string)) {
                    Text(
                        verbatim: stores.minCopies == 1
                            ? Words.storageCopyOne.string : Words.copies(stores.minCopies)
                    )
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                }
            }
        }
    }

    /// When the store was attached or removed, or the error it last reported.
    @ViewBuilder private func storeStatus(_ store: BlobStore) -> some View {
        if let error = store.error {
            RowStatus(Text(verbatim: error), tone: .needsYou, says: true)
        } else if let detached = store.detachedAt {
            RowStatus(Text(verbatim: Words.removed(Words.day(detached))))
        } else {
            RowStatus(Text(verbatim: Words.inUseSince(Words.day(store.attachedAt))))
        }
    }

    static func kindName(_ kind: BlobStoreKind) -> String {
        switch kind {
        case .disk: Words.storageKindDisk.string
        case .folder: Words.storageKindFolder.string
        case .s3: Words.storageKindBucket.string
        case .other(let name): name
        }
    }

    // MARK: Unused files

    private var unused: some View {
        let files = surface.models.fileStores
        let settings = surface.models.settings
        let unused = files.unused.flatMap { $0.count > 0 ? $0 : nil }
        let note = files.orphansProblem.map { Text(verbatim: $0.message(keepingDraft: false)) }
        // A failed read is said where the list would be; a list already read is kept, and the failure goes under it.
        return SurfaceSection(
            Text(Words.storageUnused.string),
            caption: unused == nil ? nil : note
        ) {
            if let enabled = settings.value(.blobCleanupEnabled) {
                RemoveUnusedRow(settings: settings, enabled: enabled)
            }
            if let grace = settings.value(.blobCleanupGraceSeconds) {
                KeepUnusedRow(settings: settings, graceSeconds: grace)
            }
            if let unused {
                let size = unused.bytes.formatted(.byteCount(style: .file))
                let summary = Text(
                    verbatim: unused.count == 1 ? Words.unusedOne(size) : Words.unusedSummary(unused.count, size))
                if let foundAt = unused.foundAt {
                    SurfaceRow(summary, detail: Text(verbatim: Words.found(Words.when(foundAt))))
                } else {
                    SurfaceRow(summary)
                }
            } else if let problem = files.orphansProblem {
                SurfaceRow(Text(verbatim: problem.message(keepingDraft: false)))
            } else if files.canManage {
                SurfaceRow(Text((files.noUnusedFiles ? Words.storageNoneUnused : Words.storageNoScanResult).string))
            }
        }
    }

    // MARK: Reading

    /// Reads where files are kept, the usage, the memory the Health read gives and the settings for unused files.
    private func reload() async {
        await surface.models.fileStores.reload()
        await surface.models.health.reload()
        await surface.models.settings.reload()
    }
}

/// The seconds in a day, which the grace period counts in.
private let secondsPerDay = 86_400

/// The words for how long unused files are kept.
enum StorageGrace {
    /// "Under one day" for any grace below a day, zero included; otherwise the whole days, with any part of a day dropped.
    static func words(seconds: Int) -> String {
        if seconds < secondsPerDay { return Words.storageUnderOneDay.string }
        let days = seconds / secondsPerDay
        return days == 1 ? Words.storageDayOne.string : Words.days(days)
    }
}

/// The switch that removes unused files.
///
/// It shows the value the owner set while the change is sent, then what the Marfa holds. A change the Marfa refuses puts the
/// switch back to what it holds, and says why under the row.
private struct RemoveUnusedRow: View {
    let settings: SettingsModel
    /// What the Marfa holds.
    let enabled: Bool
    /// The value sent and not yet answered, or `nil` when the switch shows what the Marfa holds.
    @State private var sent: Bool?
    @State private var refused: String?
    @Environment(\.webAuthenticationSession) private var session

    var body: some View {
        SurfaceRow(Text(Words.storageRemoveUnused.string), detail: refused.map { Text(verbatim: $0) }) {
            Toggle(isOn: Binding(get: { sent ?? enabled }, set: { send($0) })) { EmptyView() }
                .labelsHidden()
                .accessibilityLabel(Text(Words.storageRemoveUnused.string))
                .disabled(sent != nil)
                .ownerWriteControl(needs: .configManage)
        }
    }

    private func send(_ value: Bool) {
        sent = value
        refused = nil
        Task {
            let saved = await settings.set(.blobCleanupEnabled, to: value, confirmingWith: session)
            sent = nil
            if !saved { refused = settings.problem.map { $0.message(keepingDraft: false) } }
        }
    }
}

/// The stepper for how long unused files are kept, in whole days.
///
/// A grace under one day is shown as such. The stepper holds the value while a change is sent and is disabled until it
/// is answered, so a tap is never lost to a value that is not yet saved.
private struct KeepUnusedRow: View {
    let settings: SettingsModel
    /// What the Marfa holds, in seconds.
    let graceSeconds: Int
    /// The days sent and not yet answered, or `nil` when the stepper shows what the Marfa holds.
    @State private var sent: Int?
    @State private var refused: String?
    @Environment(\.webAuthenticationSession) private var session

    /// Whole days, rounded down, and at least one so the stepper stays in its range; `label` says when it is under one.
    private var heldDays: Int { max(1, graceSeconds / secondsPerDay) }

    var body: some View {
        let shown = sent ?? heldDays
        SurfaceRow(Text(Words.storageKeepUnusedFor.string), detail: refused.map { Text(verbatim: $0) }) {
            HStack(spacing: Spacing.step8) {
                Text(verbatim: label(shown))
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                Stepper(value: Binding(get: { shown }, set: { send($0) }), in: 1...3650) { EmptyView() }
                    .labelsHidden()
                    .accessibilityLabel(Text(Words.storageKeepUnusedFor.string))
                    .disabled(sent != nil)
                    .ownerWriteControl(needs: .configManage)
            }
        }
    }

    /// The grace as the stepper shows it: the value sent while a change is sent, else what the Marfa holds.
    private func label(_ days: Int) -> String {
        StorageGrace.words(seconds: sent == nil ? graceSeconds : days * secondsPerDay)
    }

    private func send(_ days: Int) {
        sent = days
        refused = nil
        Task {
            let saved = await settings.change(confirmingWith: session) {
                $0.set(.blobCleanupGraceSeconds, to: days * secondsPerDay)
            }
            sent = nil
            if !saved { refused = settings.problem.map { $0.message(keepingDraft: false) } }
        }
    }
}
