import BrowserDesign
import Marfa
import MarfaAPI
import SwiftUI

/// The folders this Mac keeps in step with the Marfa, and Stop, which takes one off this Mac and leaves its files where they are.
struct FoldersPage: View {
    let surface: OwnerSurface
    // periphery:ignore - the table reads and writes it through $selection, which Periphery does not follow
    @State private var selection: String?
    /// The folder whose Stop the owner chose, until they answer which Stop it is.
    @State private var stopping: SyncedFolder?

    var body: some View {
        let folders = surface.models.folders
        OwnerPageView(
            surface: surface, page: .folders, width: .yourMarfa, hasContent: folders.load == .loaded,
            load: folders.load, reload: folders.reload
        ) {
            MarfaHead(
                Text(Words.sectionFolders.string),
                count: folders.folders.isEmpty ? nil : Text(verbatim: String(folders.folders.count)),
                note: Text(Words.foldersCaption.string)
            ) {
                EmptyView()
            }
        } content: {
            if folders.load == .loaded, folders.folders.isEmpty {
                EmptyState(Text(Words.foldersEmpty.string), actionTitle: nil, actionSymbol: nil)
            } else {
                table
            }
            caption
        }
        .alert(
            Words.foldersStopTitle.string,
            isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
            presenting: stopping
        ) { folder in
            Button(Words.actionStopOnThisMac.string, role: .destructive) {
                Task { await folders.removeFromThisMac(folder) }
            }
            Button(Words.actionStopEverywhere.string, role: .destructive) {
                Task { await folders.stopEverywhere(folder) }
            }
            Button(BrowserDesign.Words.cancel.string, role: .cancel) {}
        } message: { _ in
            VStack(alignment: .leading, spacing: Spacing.step4) {
                Text(Words.foldersStopThisMacDetail.string)
                Text(Words.foldersStopEverywhereDetail.string)
            }
        }
        .dialogPreventsAppTermination(false)
    }

    private var table: some View {
        let folders = surface.models.folders
        return OwnerTable(
            nameTitle: Text(Words.foldersColumnFolder.string),
            columns: [
                OwnerColumn(Text(Words.foldersColumnWhere.string), width: 260, priority: 1),
                OwnerColumn(Text(Words.foldersColumnStatus.string), width: 130, priority: 2),
            ],
            rows: folders.folders,
            selection: $selection,
            actionsWidth: PartSize.tableActions,
            title: { Text(verbatim: $0.directory.lastPathComponent) },
            cell: { folder, index in
                switch index {
                case 0: Text(verbatim: folder.directory.path(percentEncoded: false))
                default: Text(folder.listed.syncPaused ? Words.foldersPaused.string : Words.foldersFollowing.string)
                }
            },
            actions: { folder in
                Button(Words.actionStop.string) { stopping = folder }
            })
    }

    /// The problem the last read or Stop had, or what Stop did: the files kept, and any changes the Marfa never received.
    @ViewBuilder private var caption: some View {
        let folders = surface.models.folders
        VStack(alignment: .leading, spacing: Spacing.step8) {
            if let problem = folders.problem {
                Text(verbatim: problem.message(keepingDraft: false))
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.needsYou)
            }
            if let removal = folders.lastRemoval {
                if !removal.removed, let reason = removal.reason {
                    Text(verbatim: reason)
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.needsYou)
                } else if removal.unsent > 0 {
                    Text(verbatim: Words.unsentChanges(Int(removal.unsent)))
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.needsYou)
                } else if removal.removed {
                    Text(verbatim: Words.foldersStopped.string)
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
        }
    }
}
