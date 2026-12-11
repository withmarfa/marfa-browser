import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// Every word the shell shows, in one place so the String Catalog and the copy stay in step.
enum Words {
    // MARK: Places
    static var home: String { String(localized: "Home", bundle: .module) }
    static var allItems: String { String(localized: "All Items", bundle: .module) }
    static var library: String { String(localized: "Library", bundle: .module) }
    static var feed: String { String(localized: "Feed", bundle: .module) }
    static var bin: String { String(localized: "Bin", bundle: .module) }
    static var tags: String { String(localized: "Tags", bundle: .module) }
    static var places: String { String(localized: "Places", bundle: .module) }
    static var items: String { String(localized: "Items", bundle: .module) }
    static var item: String { String(localized: "Item", bundle: .module) }
    static var yourMarfa: String { String(localized: "Your Marfa", bundle: .module) }
    static var goMenu: String { String(localized: "Go", bundle: .module) }
    /// The Edit menu's submenu that holds the find commands.
    static var findMenu: String { String(localized: "Find", bundle: .module) }

    // MARK: Toolbar and menus
    static var back: String { String(localized: "Back", bundle: .module) }
    static var forward: String { String(localized: "Forward", bundle: .module) }
    static var created: String { String(localized: "Created", bundle: .module) }
    static var edited: String { String(localized: "Edited", bundle: .module) }
    static var date: String { String(localized: "Date", bundle: .module) }
    static var newItem: String { String(localized: "New Item", bundle: .module) }
    static var share: String { String(localized: "Share", bundle: .module) }
    static var cancel: String { String(localized: "Cancel", bundle: .module) }

    // MARK: Narrowing
    static var tier: String { String(localized: "Tier", bundle: .module) }
    static var nothingMatches: String { String(localized: "Nothing matches", bundle: .module) }
    static var nothingMatchesHint: String {
        String(localized: "No item has all of the types, tags and tier you chose.", bundle: .module)
    }
    static var clearNarrowing: String { String(localized: "Show everything here", bundle: .module) }

    // MARK: Selection and actions
    static var addTag: String { String(localized: "Add Tag", bundle: .module) }
    static var nothingSelected: String { String(localized: "No item is selected.", bundle: .module) }

    // MARK: Small sheets
    static var save: String { String(localized: "Save", bundle: .module) }
    static var create: String { String(localized: "Create", bundle: .module) }
    static var name: String { String(localized: "Name", bundle: .module) }
    static var webAddress: String { String(localized: "Web address", bundle: .module) }
    static var newCollection: String { String(localized: "New Collection", bundle: .module) }
    static var renameCollection: String { String(localized: "Rename Collection", bundle: .module) }
    static var addWebAddress: String { String(localized: "Add Web Address", bundle: .module) }
    static var saveAsViewMessage: String {
        String(
            localized: "It keeps these filters and the sort. Every app signed in to your Marfa sees it.",
            bundle: .module)
    }
    static var addWebAddressMessage: String {
        String(localized: "Marfa saves the address as a bookmark.", bundle: .module)
    }
    static var notAWebAddress: String {
        String(localized: "This isn’t a web address, such as example.com.", bundle: .module)
    }
    /// The address a web address sheet saves, where it differs from what was typed.
    static func savesAs(_ address: String) -> String {
        String(localized: "Saves as \(address)", bundle: .module)
    }
    static func bookmarkHeld(_ name: String) -> String {
        String(localized: "A bookmark for this address is already in your Marfa: “\(name)”.", bundle: .module)
    }
    static var openBookmark: String { String(localized: "Open Bookmark", bundle: .module) }
    static var addAnother: String { String(localized: "Add Another", bundle: .module) }
    static var changeType: String { String(localized: "Change Type", bundle: .module) }
    static var type: String { String(localized: "Type", bundle: .module) }
    static var changeTypeMessage: String {
        String(
            localized: "The item keeps its properties, including any the new type doesn’t have.",
            bundle: .module)
    }
    static var nothingToSaveAsView: String {
        String(localized: "This page can’t be saved as a view.", bundle: .module)
    }
    static var viewDeleted: String { String(localized: "View deleted.", bundle: .module) }
    static func required(_ field: String) -> String { String(localized: "\(field) (required)", bundle: .module) }
    static func fieldNeeded(_ field: String) -> String { String(localized: "\(field) is needed.", bundle: .module) }
    static func typeChanged(to type: String) -> String { String(localized: "Changed to \(type).", bundle: .module) }
    static func couldNotDeleteView(_ reason: String) -> String {
        String(localized: "The view was not deleted. \(reason)", bundle: .module)
    }
    static var undo: String { String(localized: "Undo", bundle: .module) }
    static var redo: String { String(localized: "Redo", bundle: .module) }
    /// What VoiceOver says of the row or card of the item that is open.
    static var rowIsOpen: String { String(localized: "Open", bundle: .module) }
    /// The name of the accessibility action that selects a row or card.
    static var selectRow: String { String(localized: "Select", bundle: .module) }

    static func itemCount(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 item", bundle: .module)
            : String(localized: "\(count.formatted()) items", bundle: .module)
    }

    static func addTagTitle(count: Int) -> String {
        count == 1
            ? String(localized: "Add a tag to this item", bundle: .module)
            : String(localized: "Add a tag to \(count) items", bundle: .module)
    }

    static func done(_ action: ItemAction, count: Int) -> String {
        let one = count == 1
        switch action {
        case .setTier(.library):
            return one
                ? String(localized: "Moved to the Library.", bundle: .module)
                : String(localized: "\(count) items moved to the Library.", bundle: .module)
        case .setTier(.feed):
            return one
                ? String(localized: "Moved to the Feed.", bundle: .module)
                : String(localized: "\(count) items moved to the Feed.", bundle: .module)
        case .archive:
            return one
                ? String(localized: "Archived.", bundle: .module)
                : String(localized: "\(count) items archived.", bundle: .module)
        case .unarchive:
            return one
                ? String(localized: "Unarchived.", bundle: .module)
                : String(localized: "\(count) items unarchived.", bundle: .module)
        case .moveToBin:
            return one
                ? String(localized: "Moved to the Bin.", bundle: .module)
                : String(localized: "\(count) items moved to the Bin.", bundle: .module)
        case .restore:
            return one
                ? String(localized: "Restored.", bundle: .module)
                : String(localized: "\(count) items restored.", bundle: .module)
        case .addTag(let name):
            return one
                ? String(localized: "Tagged \(name).", bundle: .module)
                : String(localized: "\(count) items tagged \(name).", bundle: .module)
        case .removeTag(let name):
            return one
                ? String(localized: "Removed the tag \(name).", bundle: .module)
                : String(localized: "Removed the tag \(name) from \(count) items.", bundle: .module)
        }
    }

    static func purged(count: Int) -> String {
        count == 1
            ? String(localized: "Deleted permanently.", bundle: .module)
            : String(localized: "\(count) items deleted permanently.", bundle: .module)
    }

    static func failure(_ reason: String, count: Int, of total: Int?) -> String {
        guard let total, total > 1 else { return reason }
        return String(localized: "\(count) of \(total) items could not be changed. \(reason)", bundle: .module)
    }

    static func deleteProgressTitle(_ stage: DeleteFlow.DeleteProgress.Stage) -> String {
        switch stage {
        case .reading: String(localized: "Reading what goes to the Bin…", bundle: .module)
        case .deleting: String(localized: "Moving items to the Bin…", bundle: .module)
        }
    }

    /// Names a delete under way where a quit says it did not finish.
    static func deleteWork(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .moveToBin: String(localized: "Moving items to the Bin", bundle: .module)
        case .purge: String(localized: "Deleting items permanently", bundle: .module)
        case .emptyBin: String(localized: "Emptying the Bin", bundle: .module)
        case .deleteView: String(localized: "Deleting the view", bundle: .module)
        case .deleteCollection: String(localized: "Deleting the collection", bundle: .module)
        }
    }

    /// Why a quit stops when a delete has not finished in time, and what quitting then leaves.
    static func deleteOutOfTime(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .moveToBin:
            String(localized: "It’s still running. If you quit, some items may not be moved.", bundle: .module)
        case .purge:
            String(localized: "It’s still running. If you quit, some items may not be deleted.", bundle: .module)
        case .emptyBin:
            String(localized: "It’s still running. If you quit, some items may stay in the Bin.", bundle: .module)
        case .deleteView:
            String(localized: "It’s still running. If you quit, the view may not be deleted.", bundle: .module)
        case .deleteCollection:
            String(
                localized: "It’s still running. If you quit, some of its items may not be moved.", bundle: .module)
        }
    }

    static func deleteProgressCount(_ done: Int, of total: Int) -> String {
        String(localized: "\(done) of \(total) items", bundle: .module)
    }

    static func notBinnedBecauseUnsaved(_ reason: String) -> String {
        String(
            localized: "Nothing was moved to the Bin, because this item’s text was not saved. \(reason)",
            bundle: .module)
    }
    /// What is said of a change asked of items in the Bin, which cannot be changed until they are restored.
    static func inBinCantChange(count: Int) -> String {
        count == 1
            ? String(localized: "This item is in the Bin. Restore it to change it.", bundle: .module)
            : String(localized: "These items are in the Bin. Restore them to change them.", bundle: .module)
    }
    static func couldNotReadDelete(_ reason: String) -> String {
        String(
            localized: "Nothing was moved to the Bin, because Marfa can’t tell what would go there. \(reason)",
            bundle: .module)
    }

    static var binEmptied: String { String(localized: "The Bin is empty.", bundle: .module) }
    /// Why an item the Bin's list no longer shows, such as one a read pushed past the pages read, is not deleted.
    static var notShownInBin: String {
        String(
            localized: "The Bin’s list doesn’t show the item anymore. Find it in the Bin and try again.",
            bundle: .module)
    }

    /// Why nothing goes to the Bin when the window that asked has gone, so nothing there can be saved first.
    static var windowGoneBeforeSaving: String {
        String(localized: "The window closed before its text could be saved.", bundle: .module)
    }

    // MARK: Confirmations
    @MainActor static func confirmTitle(_ confirmation: DeleteFlow.Confirmation?) -> String {
        switch confirmation?.kind {
        case .deleteView:
            if let name = confirmation?.name, !name.isEmpty {
                String(localized: "Delete the view “\(name)”?", bundle: .module)
            } else {
                String(localized: "Delete this view?", bundle: .module)
            }
        case .deleteCollection:
            if let name = confirmation?.name, !name.isEmpty {
                String(localized: "Delete the collection “\(name)”?", bundle: .module)
            } else {
                String(localized: "Delete this collection?", bundle: .module)
            }
        case .emptyBin:
            if confirmation?.binHasMore != true {
                String(localized: "Empty the Bin?", bundle: .module)
            } else if confirmation?.ids.count == 1 {
                String(localized: "Delete the item shown permanently?", bundle: .module)
            } else {
                String(
                    localized: "Delete the \(confirmation?.ids.count ?? 0) items shown permanently?", bundle: .module)
            }
        case .purge:
            if (confirmation?.ids.count ?? 1) != 1 {
                String(localized: "Delete \(confirmation?.ids.count ?? 0) items permanently?", bundle: .module)
            } else if let name = confirmation?.name, !name.isEmpty {
                String(localized: "Delete “\(name)” permanently?", bundle: .module)
            } else {
                String(localized: "Delete this item permanently?", bundle: .module)
            }
        case .moveToBin, nil:
            (confirmation?.ids.count ?? 1) == 1
                ? String(localized: "Move this item to the Bin?", bundle: .module)
                : String(localized: "Move \(confirmation?.ids.count ?? 0) items to the Bin?", bundle: .module)
        }
    }

    /// The question's button, which empties the Bin only where the list shows all of it.
    static func confirmButton(_ confirmation: DeleteFlow.Confirmation) -> String {
        confirmation.kind == .emptyBin && confirmation.binHasMore
            ? String(localized: "Delete", bundle: .module) : confirmButton(confirmation.kind)
    }

    static func confirmButton(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .emptyBin: String(localized: "Empty Bin", bundle: .module)
        case .purge: String(localized: "Delete", bundle: .module)
        case .moveToBin: DesignWords.moveToBin.string
        case .deleteView: String(localized: "Delete View", bundle: .module)
        case .deleteCollection: String(localized: "Delete Collection", bundle: .module)
        }
    }

    static func confirmMessage(_ confirmation: DeleteFlow.Confirmation, names: TypeNames) -> String {
        switch confirmation.kind {
        case .deleteView: String(localized: "It’s deleted for every app. Its items stay.", bundle: .module)
        case .deleteCollection:
            [
                collectionTakes(confirmation.preview, names: names),
                refusedNote(confirmation.preview?.refused ?? [], toBin: true),
                String(localized: "Restore brings back all of it.", bundle: .module),
            ].compactMap { $0 }.joined(separator: " ")
        case .emptyBin:
            [
                binEmptyTakes(count: confirmation.ids.count, hasMore: confirmation.binHasMore),
                String(localized: "You can’t undo this.", bundle: .module),
            ].joined(separator: " ")
        case .purge:
            [
                confirmation.ids.count == 1
                    ? String(localized: "The item is deleted permanently.", bundle: .module)
                    : String(localized: "\(confirmation.ids.count) items are deleted permanently.", bundle: .module),
                refusedNote(confirmation.purge?.refused ?? [], toBin: false),
                String(localized: "You can’t undo this.", bundle: .module),
            ].compactMap { $0 }.joined(separator: " ")
        case .moveToBin:
            [
                deleteTakes(confirmation, names: names),
                refusedNote(confirmation.preview?.refused ?? [], toBin: true),
                String(localized: "Restore brings back all of it.", bundle: .module),
            ].compactMap { $0 }.joined(separator: " ")
        }
    }

    /// What an empty of the Bin deletes: the items the list shows, and where the Bin holds more, that those stay.
    static func binEmptyTakes(count: Int, hasMore: Bool) -> String {
        switch (hasMore, count == 1) {
        case (false, true): String(localized: "The item in the Bin is deleted permanently.", bundle: .module)
        case (false, false):
            String(localized: "The \(count) items in the Bin are deleted permanently.", bundle: .module)
        case (true, true):
            String(
                localized: "The item shown is deleted permanently. Items the list hasn’t shown yet stay in the Bin.",
                bundle: .module)
        case (true, false):
            String(
                localized:
                    "The \(count) items shown are deleted permanently. Items the list hasn’t shown yet stay in the Bin.",
                bundle: .module)
        }
    }

    /// What goes to the Bin with a collection, as the server's preview names it, and that the rest of it stays.
    ///
    /// Without a preview, because the Marfa cannot be reached, it says so and claims nothing.
    static func collectionTakes(_ preview: DeletePreview?, names: TypeNames) -> String {
        guard let preview else {
            return String(
                localized: "Your Marfa can’t be reached, so what goes to the Bin with this collection can’t be shown.",
                bundle: .module)
        }
        let count = preview.othersCount
        if count == 0 {
            return String(localized: "Nothing else goes to the Bin with it. Its items stay.", bundle: .module)
        }
        let goes: String
        if preview.takenIsWhole, preview.countIsExact, let list = takenList(preview.taken, names: names) {
            goes =
                count == 1
                ? String(localized: "\(list) also goes to the Bin.", bundle: .module)
                : String(localized: "\(list) also go to the Bin.", bundle: .module)
        } else if !preview.countIsExact {
            goes = String(localized: "Up to \(count) other items also go to the Bin.", bundle: .module)
        } else {
            goes =
                count == 1
                ? String(localized: "1 other item also goes to the Bin.", bundle: .module)
                : String(localized: "\(count) other items also go to the Bin.", bundle: .module)
        }
        return goes + " " + String(localized: "Everything else in it stays.", bundle: .module)
    }

    /// How many of the items asked for cannot be moved to the Bin, or deleted from it, and the first reason.
    private static func refusedNote(_ refused: [BatchResult.Failure], toBin: Bool) -> String? {
        guard let first = refused.first else { return nil }
        return toBin
            ? String(
                localized: "\(refused.count) of the items can’t be moved to the Bin. \(first.reason)", bundle: .module)
            : String(localized: "\(refused.count) of the items can’t be deleted. \(first.reason)", bundle: .module)
    }

    /// What goes to the Bin with the items named: by type where the server listed every one, else how many.
    private static func deleteTakes(_ confirmation: DeleteFlow.Confirmation, names: TypeNames) -> String {
        guard let preview = confirmation.preview else {
            return confirmation.ids.count == 1
                ? String(
                    localized: "Your Marfa can’t be reached, so what goes to the Bin with this item can’t be shown.",
                    bundle: .module)
                : String(
                    localized: "Your Marfa can’t be reached, so what goes to the Bin with these items can’t be shown.",
                    bundle: .module)
        }
        let count = preview.othersCount
        if count == 0 { return String(localized: "Nothing else goes to the Bin with them.", bundle: .module) }
        if preview.takenIsWhole, preview.countIsExact, let list = takenList(preview.taken, names: names) {
            return count == 1
                ? String(localized: "\(list) also goes to the Bin.", bundle: .module)
                : String(localized: "\(list) also go to the Bin.", bundle: .module)
        }
        if !preview.countIsExact {
            return String(localized: "Up to \(count) other items also go to the Bin.", bundle: .module)
        }
        return count == 1
            ? String(localized: "1 other item also goes to the Bin.", bundle: .module)
            : String(localized: "\(count) other items also go to the Bin.", bundle: .module)
    }

    /// The items a delete takes, counted by type, most first: `2 Notes and 1 File`.
    ///
    /// Items of a type the shell cannot name are counted together, last.
    private static func takenList(_ taken: [DeletePreview.Taken], names: TypeNames) -> String? {
        guard !taken.isEmpty else { return nil }
        var counts: [String: Int] = [:]
        var unnamed = 0
        for item in taken {
            if names.entry(item.type) == nil { unnamed += 1 } else { counts[item.type, default: 0] += 1 }
        }
        var parts = counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map { type, count in
            count == 1 ? "1 \(names.label(type))" : "\(count) \(names.plural(type))"
        }
        if unnamed > 0 {
            let others = !parts.isEmpty
            parts.append(
                unnamed == 1
                    ? (others
                        ? String(localized: "1 other item", bundle: .module)
                        : String(localized: "1 item", bundle: .module))
                    : (others
                        ? String(localized: "\(unnamed) other items", bundle: .module)
                        : String(localized: "\(unnamed) items", bundle: .module)))
        }
        return parts.formatted(.list(type: .and))
    }

    // MARK: Lists
    static var today: String { String(localized: "Today", bundle: .module) }
    static var yesterday: String { String(localized: "Yesterday", bundle: .module) }
    static var earlier: String { String(localized: "Earlier", bundle: .module) }
    static var source: String { String(localized: "Source", bundle: .module) }
    static var collections: String { String(localized: "Collections", bundle: .module) }
    static var allCollections: String { String(localized: "All Collections", bundle: .module) }
    static var couldNotReadNested: String {
        String(localized: "Could not read the collections in this one", bundle: .module)
    }
    static var filterValue: String { String(localized: "Value", bundle: .module) }

    /// The heading over the rows of one day in a list grouped by day: `Tuesday 1 December` for a day of the week before.
    static func dayHeading(_ group: DayGroup) -> String {
        switch group {
        case .today: today
        case .yesterday: yesterday
        case .earlier: earlier
        case .day(let date): date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    /// The label over a column, and its name in the Columns menu.
    static func columnName(_ column: ListColumn) -> String {
        switch column {
        case .type: typeGroup
        case .source: source
        case .tier: tier
        }
    }

    /// The label over the column of dates, which follows the order the list is in.
    static func dateColumn(_ sort: SortChoice) -> String {
        switch sort {
        case .created: created
        case .edited: edited
        case .date: date
        case .lastActivity: DesignWords.sortLastActivity.string
        }
    }

    /// The name of a field in the filter editor.
    static func filterField(_ field: FilterCondition.Field) -> String {
        switch field {
        case .tier: tier
        case .tag: String(localized: "Tag", bundle: .module)
        case .type: typeGroup
        }
    }

    // MARK: Sync status
    static var offline: String { String(localized: "Offline", bundle: .module) }
    static var notSyncing: String { String(localized: "Not Syncing", bundle: .module) }
    static var signInAgain: String { String(localized: "Sign In Again", bundle: .module) }

    // MARK: States
    static var reading: String { String(localized: "Reading…", bundle: .module) }
    static var couldNotReadList: String { String(localized: "Could not read this list", bundle: .module) }
    static var stillFilling: String {
        String(localized: "Still catching up with your Marfa. More items will appear.", bundle: .module)
    }
    static var wayAddFiles: String {
        String(localized: "Pictures, PDFs, recordings, anything on this Mac.", bundle: .module)
    }
    static var noViews: String { String(localized: "No views yet", bundle: .module) }
    static var noViewsHint: String {
        String(
            localized: "A view keeps a list’s filters and order. Filter any list, then choose Save as View.",
            bundle: .module)
    }
    static var noArchivedCollections: String { String(localized: "No archived collections", bundle: .module) }
    static var noCollections: String { String(localized: "No collections yet", bundle: .module) }
    static var noCollectionsHint: String {
        String(localized: "A collection gathers the items you choose, of any type.", bundle: .module)
    }

    static func emptyPlace(_ place: Place) -> String {
        switch place {
        case .bin: String(localized: "The Bin is empty", bundle: .module)
        case .feed: String(localized: "The Feed is empty", bundle: .module)
        case .library: String(localized: "The Library is empty", bundle: .module)
        default: String(localized: "No items here", bundle: .module)
        }
    }

    static func linkNotice(_ link: LinkState) -> String? {
        switch link {
        case .online: nil
        case .connecting: String(localized: "Connecting to your Marfa…", bundle: .module)
        case .offline:
            String(localized: "Offline. Changes are kept and sent when your Marfa can be reached.", bundle: .module)
        case .stopped: String(localized: "Syncing has stopped. Your changes are kept.", bundle: .module)
        case .signInRefused: String(localized: "Your Marfa refused the sign-in. Sign in again.", bundle: .module)
        }
    }

    static func reason(_ error: any Error) -> String {
        (error as? any LocalizedError)?.errorDescription ?? String(describing: error)
    }

    static func stateName(_ state: ItemState) -> String {
        switch state {
        case .active: ""
        case .archived: DesignWords.archived.string
        case .trashed: String(localized: "In Bin", bundle: .module)
        case .revoked: String(localized: "Revoked", bundle: .module)
        }
    }

    // MARK: One item
    static var itemGone: String { String(localized: "This item is gone", bundle: .module) }
    static var itemGoneHint: String {
        String(localized: "It was deleted somewhere else, so there is nothing to show here.", bundle: .module)
    }
    static var itemGoneTextKept: String {
        String(
            localized:
                "It was deleted somewhere else. Any text you hadn’t saved is kept in a file, and you’re told where.",
            bundle: .module)
    }
    static var itemInBin: String { String(localized: "This item is in the Bin.", bundle: .module) }
    static var closeMarfa: String { String(localized: "Close Marfa", bundle: .module) }
    static var closeItem: String { String(localized: "Close", bundle: .module) }
    static var otherMarfa: String { String(localized: "This window belongs to another Marfa", bundle: .module) }

    // MARK: Search, columns and views
    static var searchFailed: String { String(localized: "Search did not finish", bundle: .module) }
    static var typeGroup: String { String(localized: "Type", bundle: .module) }
    static var viewOrderNotApplied: String {
        String(
            localized: "This view's order could not be applied, so it is listed in the usual order.", bundle: .module)
    }
    static var viewMissing: String { String(localized: "This view is no longer there.", bundle: .module) }

    // MARK: Files and links
    static var noFile: String { String(localized: "This item holds no file.", bundle: .module) }
    static var couldNotShowFile: String { String(localized: "The file could not be shown.", bundle: .module) }
    static var noLink: String { String(localized: "This item has no link yet.", bundle: .module) }
    static var linkCopied: String { String(localized: "Link copied.", bundle: .module) }

    static func filesAdded(_ count: Int) -> String {
        count == 1
            ? String(localized: "Added 1 file.", bundle: .module)
            : String(localized: "Added \(count) files.", bundle: .module)
    }

    static func filesNotAdded(failed: Int, of total: Int) -> String {
        String(localized: "\(failed) of \(total) files could not be added.", bundle: .module)
    }

    // MARK: Changes the Marfa has not taken
    static var untitled: String { String(localized: "Untitled", bundle: .module) }
    static var openItem: String { String(localized: "Open Item", bundle: .module) }
    static var copyText: String { String(localized: "Copy Text", bundle: .module) }
    static var notSentReason: String { String(localized: "Marfa has not taken this change.", bundle: .module) }
    static var refusedDetail: String {
        String(
            localized:
                "Your words stay on this Mac. Copy Text keeps them elsewhere: signing out asks before it discards them.",
            bundle: .module)
    }
    static var waitingDetail: String {
        String(localized: "They are kept on this Mac and go when Marfa can take them.", bundle: .module)
    }

    // MARK: Changing a property and picking a tag
    static var searchOrAddTag: String { String(localized: "Search or add a tag", bundle: .module) }
    static var showAllTags: String { String(localized: "Show All Tags", bundle: .module) }
    static var noValue: String { String(localized: "Add", bundle: .module) }
    /// An empty property that cannot be changed here.
    static var noValueReadOnly: String { String(localized: "None", bundle: .module) }

    static func addAsNewTag(_ name: String) -> String {
        String(localized: "Add “\(name)” as a New Tag", bundle: .module)
    }

    static func notAccepted(_ reason: String) -> String {
        String(localized: "Not accepted: \(reason)", bundle: .module)
    }

    /// What a property's control says when the item changed under it: the value it holds now, or that it holds none,
    /// and how the person replaces it.
    static func changedElsewhere(_ now: String?, how: PropertyEditModel.Resend) -> String {
        switch (how, now) {
        case (.typed, let now?):
            String(
                localized: "Changed elsewhere to “\(now)”. Press Return to replace it, or Esc to leave it.",
                bundle: .module)
        case (.typed, nil):
            String(
                localized: "Changed elsewhere and now has no value. Press Return to replace it, or Esc to leave it.",
                bundle: .module)
        case (.chosen, let now?):
            String(localized: "Changed elsewhere to “\(now)”. Click Send Again to replace it.", bundle: .module)
        case (.chosen, nil):
            String(
                localized: "Changed elsewhere and now has no value. Click Send Again to replace it.", bundle: .module)
        case (.setAside, let now?):
            String(localized: "Changed elsewhere to “\(now)”. Click Try Again to replace it.", bundle: .module)
        case (.setAside, nil):
            String(localized: "Changed elsewhere and now has no value. Click Try Again to replace it.", bundle: .module)
        }
    }

    /// What a property's control says when every rewrite met a newer version of the item, though the property itself
    /// did not change, and how the person tries again.
    static func keptChanging(how: PropertyEditModel.Resend) -> String {
        switch how {
        case .typed:
            String(localized: "This item kept changing while it was saved. Press Return to try again.", bundle: .module)
        case .chosen:
            String(localized: "This item kept changing while it was saved. Click Send Again.", bundle: .module)
        case .setAside:
            String(localized: "This item kept changing while it was saved. Click Try Again.", bundle: .module)
        }
    }

    /// Under the heading of changes not taken, when they are only values set aside.
    static var setAsideDetail: String {
        String(
            localized: "These values weren’t saved. Try Again saves one, and Copy Value keeps it elsewhere.",
            bundle: .module)
    }

    /// Under the Add Tag sheet's picker, when too many items are selected to read which tags they carry.
    static func tagsNotMarked(_ most: Int) -> String {
        String(
            localized: "Tags aren’t marked for more than \(most) items, so choosing a tag adds it to all of them.",
            bundle: .module)
    }

    /// A property of a named item, as a quit or a close names a value it could not save.
    static func propertyOfItem(_ label: String, _ item: String) -> String {
        String(localized: "\(label) in “\(item)”", bundle: .module)
    }

    /// The heading of a change that could not be saved after its control went.
    static func propertyNotSaved(_ label: String, _ item: String) -> String {
        String(localized: "\(label) in “\(item)” was not saved.", bundle: .module)
    }

    static var copyValue: String { String(localized: "Copy Value", bundle: .module) }
    /// Why a value is set aside when its page went before its save answered.
    static var didNotFinishInTime: String {
        String(localized: "It didn’t finish saving in time. Click Try Again.", bundle: .module)
    }
    /// A tag write under way, as a quit or a report names it when the tag cannot be added.
    static func addingTag(_ name: String) -> String {
        String(localized: "Adding the tag “\(name)”", bundle: .module)
    }
    /// A tag write under way, as a quit or a report names it when the tag cannot be taken off.
    static func removingTag(_ name: String) -> String {
        String(localized: "Removing the tag “\(name)”", bundle: .module)
    }
    /// Why a tag write changed no item, when Marfa gave no reason.
    static var tagNotChanged: String { String(localized: "No item took the change.", bundle: .module) }
    static var discard: String { String(localized: "Discard", bundle: .module) }
    static var addTime: String { String(localized: "Add Time", bundle: .module) }
    static var removeTime: String { String(localized: "Remove Time", bundle: .module) }

    static func tagProblem(_ problem: TagName.Problem) -> String {
        switch problem {
        case .tooLong: String(localized: "A tag can be at most \(TagName.longest) characters.", bundle: .module)
        case .dotSegment: String(localized: "A tag cannot be “.” or “..”.", bundle: .module)
        case .favourite: String(localized: "The star adds and removes this tag.", bundle: .module)
        }
    }

    static func requiredProperty(_ label: String) -> String {
        String(localized: "\(label) is required, so it cannot be left empty.", bundle: .module)
    }

    static func entryProblem(_ problem: any Error) -> String {
        switch problem as? PropertyEntryProblem {
        case .notANumber: String(localized: "Enter a number.", bundle: .module)
        case .notWhole: String(localized: "Enter a whole number.", bundle: .module)
        case .notAnAddress: String(localized: "Enter a full web address, such as https://example.com.", bundle: .module)
        case .notAnEmail: String(localized: "Enter an email address.", bundle: .module)
        case nil: String(localized: "This value cannot be used.", bundle: .module)
        }
    }

    // MARK: A window whose Marfa is not open

    static func opening(_ address: String) -> String {
        String(localized: "Opening \(address)…", bundle: .module)
    }

    static var signIn: String { String(localized: "Sign In", bundle: .module) }

    static var useDifferentMarfa: String { String(localized: "Use a Different Marfa…", bundle: .module) }

    static func cantReach(_ address: String) -> String {
        String(localized: "Can’t reach \(address)", bundle: .module)
    }

    static var cantReachDetail: String {
        String(
            localized: "Check that the address is right and that this Mac is online, then try again.", bundle: .module)
    }

    static var noMarfaToOpen: String { String(localized: "No Marfa to open", bundle: .module) }
}
