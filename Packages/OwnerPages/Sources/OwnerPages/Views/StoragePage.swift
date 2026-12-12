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
            surface: surface, page: .fileStorage, width: .yourMarfa, hasContent: files.stores != nil,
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
        return SurfaceSection(Text(Words.usageTitle.string), grouped: false) {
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
        let orphans = files.orphans
        let bytes = orphans.reduce(Int64(0)) { $0 + $1.size }
        return SurfaceSection(
            Text(Words.storageUnused.string),
            caption: files.problem.map { Text(verbatim: $0.message(keepingDraft: false)) }
        ) {
            if let enabled = settings.value(.blobCleanupEnabled) {
                SurfaceRow(Text(Words.storageRemoveUnused.string)) {
                    Toggle(isOn: removesUnused(settings, enabled)) { EmptyView() }
                        .labelsHidden()
                        .accessibilityLabel(Text(Words.storageRemoveUnused.string))
                        .disabled(!settings.changeAllowance.isAllowed)
                }
            }
            if let grace = settings.value(.blobCleanupGraceSeconds) {
                SurfaceRow(Text(Words.storageKeepUnusedFor.string)) {
                    HStack(spacing: Spacing.step8) {
                        let days = max(1, grace / Self.secondsPerDay)
                        Text(verbatim: days == 1 ? Words.storageDayOne.string : Words.days(days))
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                        Stepper(value: keptDays(settings, days), in: 1...3650) { EmptyView() }
                            .labelsHidden()
                            .accessibilityLabel(Text(Words.storageKeepUnusedFor.string))
                            .disabled(!settings.changeAllowance.isAllowed)
                    }
                }
            }
            if let newest = orphans.map(\.reportedAt).max() {
                SurfaceRow(
                    Text(
                        verbatim: orphans.count == 1
                            ? Words.unusedOne(bytes.formatted(.byteCount(style: .file)))
                            : Words.unusedSummary(orphans.count, bytes.formatted(.byteCount(style: .file)))),
                    detail: Text(verbatim: Words.found(Words.when(newest))))
            } else {
                SurfaceRow(Text(Words.storageNoneUnused.string))
            }
        }
    }

    private static let secondsPerDay = 86_400

    private func removesUnused(_ settings: SettingsModel, _ enabled: Bool) -> Binding<Bool> {
        Binding(
            get: { enabled },
            set: { value in Task { await settings.set(.blobCleanupEnabled, to: value) } })
    }

    private func keptDays(_ settings: SettingsModel, _ days: Int) -> Binding<Int> {
        Binding(
            get: { days },
            set: { value in
                Task { await settings.change { $0.set(.blobCleanupGraceSeconds, to: value * Self.secondsPerDay) } }
            })
    }

    // MARK: Reading

    /// Reads where files are kept, the usage, the memory the Health read gives and the settings for unused files.
    private func reload() async {
        await surface.models.fileStores.reload()
        await surface.models.health.reload()
        await surface.models.settings.reload()
    }
}
