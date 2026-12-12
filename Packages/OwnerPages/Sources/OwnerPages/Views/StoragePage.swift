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
        MarfaHead(
            Text(Words.sectionStorage.string), lead: Text(Words.storageLead.string),
            leading: { MarfaMark() }, controls: { EmptyView() })
    }

    // MARK: Usage

    private var usage: some View {
        let files = surface.models.fileStores
        let memory = surface.models.health.metrics?.process.memoryBytes
        return SurfaceSection(Text(Words.usageTitle.string)) {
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
        return SurfaceSection(Text(Words.storageWhereKept.string)) {
            if let stores = files.stores {
                ForEach(stores.stores, id: \.id) { store in
                    SurfaceRow(Text(verbatim: Self.kindName(store.kind)), detail: Text(verbatim: store.locator)) {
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
        let orphans = files.orphans
        let bytes = orphans.reduce(Int64(0)) { $0 + $1.size }
        return SurfaceSection(
            Text(Words.storageUnused.string),
            caption: files.problem.map { Text(verbatim: $0.message(keepingDraft: false)) }
        ) {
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

    // MARK: Reading

    /// Reads where files are kept and the usage, and the memory the Health read gives.
    private func reload() async {
        await surface.models.fileStores.reload()
        await surface.models.health.reload()
    }
}
