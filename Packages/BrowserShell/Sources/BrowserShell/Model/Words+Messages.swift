import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// The shell's words that take a name, a count or another value, and the ones that choose among words by what is shown.
extension Words {
    // MARK: Small sheets
    /// The address a web address sheet saves, where it differs from what was typed.
    static func savesAs(_ address: String) -> String { text("sheets.savesAs", "Saves as \(address)") }

    static func bookmarkHeld(_ name: String) -> String {
        text("sheets.bookmarkHeld", "A bookmark for this address is already in your Marfa: “\(name)”.")
    }

    static func required(_ field: String) -> String { text("sheets.required", "\(field) (required)") }

    static func fieldNeeded(_ field: String) -> String { text("sheets.fieldNeeded", "\(field) is needed.") }

    static func typeChanged(to type: String) -> String { text("sheets.typeChanged", "Changed to \(type).") }

    static func couldNotDeleteView(_ reason: String) -> String {
        text("sheets.couldNotDeleteView", "The view was not deleted. \(reason)")
    }

    /// What VoiceOver says for a Show All on Home, naming the section it shows.
    static func showAllIn(_ section: String) -> String { text("home.showAllIn", "Show all in \(section)") }

    // MARK: Counts and what was done
    static func itemCount(_ count: Int) -> String { text("lists.itemCount", "\(count) items") }

    static func addTagTitle(count: Int) -> String {
        text("selection.addTagTitle", "Add a tag to \(count) items")
    }

    static func done(_ action: ItemAction, count: Int) -> String {
        switch action {
        case .setTier(.library): text("done.library", "\(count) items moved to the Library.")
        case .setTier(.feed): text("done.feed", "\(count) items moved to the Feed.")
        case .archive: text("done.archive", "\(count) items archived.")
        case .unarchive: text("done.unarchive", "\(count) items unarchived.")
        case .moveToBin: text("done.bin", "\(count) items moved to the Bin.")
        case .restore: text("done.restore", "\(count) items restored.")
        case .addTag(let name): text("done.addTag", "\(count) items tagged \(name).")
        case .removeTag(let name): text("done.removeTag", "Removed the tag \(name) from \(count) items.")
        }
    }

    /// What is said when every item was already as `action` asks, or `nil` for an action with no such state.
    static func alreadyDone(_ action: ItemAction, count: Int) -> String? {
        switch action {
        case .setTier(.library): text("done.alreadyLibrary", "\(count) items are already in the Library.")
        case .setTier(.feed): text("done.alreadyFeed", "\(count) items are already in the Feed.")
        case .archive: text("done.alreadyArchive", "\(count) items are already archived.")
        case .unarchive: text("done.alreadyUnarchive", "\(count) items aren’t archived.")
        case .moveToBin: text("done.alreadyBin", "\(count) items are already in the Bin.")
        case .restore, .addTag, .removeTag: nil
        }
    }

    static func purged(count: Int) -> String { text("done.purged", "\(count) items deleted permanently.") }

    static func failure(_ reason: String, count: Int, of total: Int?) -> String {
        guard let total, total > 1 else { return reason }
        return text("delete.failure", "\(count) of \(total) items could not be changed. \(reason)")
    }

    // MARK: Deleting
    static func deleteProgressTitle(_ stage: DeleteFlow.DeleteProgress.Stage) -> String {
        switch stage {
        case .reading: deleteProgressReading.string
        case .deleting: deleteProgressDeleting.string
        case .waiting: deleteProgressWaiting.string
        }
    }

    /// Names a delete under way where a quit says it did not finish.
    static func deleteWork(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .moveToBin: deleteWorkMoveToBin.string
        case .purge: deleteWorkPurge.string
        case .emptyBin: deleteWorkEmptyBin.string
        case .deleteView: deleteWorkDeleteView.string
        case .deleteCollection: deleteWorkDeleteCollection.string
        }
    }

    /// Why a quit stops when a delete has not finished in time, and what quitting then leaves.
    static func deleteOutOfTime(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .moveToBin: outOfTimeMoveToBin.string
        case .purge: outOfTimePurge.string
        case .emptyBin: outOfTimeEmptyBin.string
        case .deleteView: outOfTimeDeleteView.string
        case .deleteCollection: outOfTimeDeleteCollection.string
        }
    }

    static func deleteProgressCount(_ done: Int, of total: Int) -> String {
        text("delete.progressCount", "\(done) of \(total) items")
    }

    static func notBinnedBecauseUnsaved(_ reason: String) -> String {
        text(
            "delete.notBinnedUnsaved", "Nothing was moved to the Bin, because this item’s text was not saved. \(reason)"
        )
    }

    /// What is said of a change asked of items in the Bin, which cannot be changed until they are restored.
    static func inBinCantChange(count: Int) -> String {
        count == 1 ? inBinCantChangeOne.string : inBinCantChangeMany.string
    }

    static func couldNotReadDelete(_ reason: String) -> String {
        text(
            "delete.couldNotRead",
            "Nothing was moved to the Bin, because Marfa can’t tell what would go there. \(reason)")
    }

    // MARK: Confirmations
    @MainActor static func confirmTitle(_ confirmation: DeleteFlow.Confirmation?) -> String {
        let named = confirmation?.name.isEmpty == false ? confirmation?.name : nil
        switch confirmation?.kind {
        case .deleteView:
            if let named { return text("confirm.deleteViewNamed", "Delete the view “\(named)”?") }
            return confirmDeleteViewUnnamed.string
        case .deleteCollection:
            if let named { return text("confirm.deleteCollectionNamed", "Delete the collection “\(named)”?") }
            return confirmDeleteCollectionUnnamed.string
        case .emptyBin:
            if confirmation?.binHasMore != true { return confirmEmptyBin.string }
            return text("confirm.deleteShown", "Delete the \(confirmation?.ids.count ?? 0) items shown permanently?")
        case .purge:
            let count = confirmation?.ids.count ?? 1
            if count == 1, let named { return text("confirm.purgeNamed", "Delete “\(named)” permanently?") }
            return text("confirm.purge", "Delete \(count) items permanently?")
        case .moveToBin, nil:
            return text("confirm.moveToBin", "Move \(confirmation?.ids.count ?? 1) items to the Bin?")
        }
    }

    /// The question's button, which empties the Bin only where the list shows all of it.
    static func confirmButton(_ confirmation: DeleteFlow.Confirmation) -> String {
        confirmation.kind == .emptyBin && confirmation.binHasMore
            ? confirmDelete.string : confirmButton(confirmation.kind)
    }

    static func confirmButton(_ kind: DeleteFlow.Confirmation.Kind) -> String {
        switch kind {
        case .emptyBin: confirmEmptyBinButton.string
        case .purge: confirmDelete.string
        case .moveToBin: DesignWords.moveToBin.string
        case .deleteView: confirmDeleteViewButton.string
        case .deleteCollection: confirmDeleteCollectionButton.string
        }
    }

    static func confirmMessage(_ confirmation: DeleteFlow.Confirmation, names: TypeNames) -> String {
        switch confirmation.kind {
        case .deleteView: confirmViewMessage.string
        case .deleteCollection:
            binMessage(
                takes: collectionTakes(confirmation.preview, names: names),
                refused: refusedNote(confirmation.preview?.refused ?? [], toBin: true))
        case .emptyBin:
            text(
                "confirm.messageEmptyBin",
                "\(binEmptyTakes(count: confirmation.ids.count, hasMore: confirmation.binHasMore)) You can’t undo this."
            )
        case .purge:
            if let refused = refusedNote(confirmation.purge?.refused ?? [], toBin: false) {
                text(
                    "confirm.messagePurgeRefused",
                    "\(confirmation.ids.count) items are deleted permanently. \(refused) You can’t undo this.")
            } else {
                text(
                    "confirm.messagePurge",
                    "\(confirmation.ids.count) items are deleted permanently. You can’t undo this.")
            }
        case .moveToBin:
            binMessage(
                takes: deleteTakes(confirmation, names: names),
                refused: refusedNote(confirmation.preview?.refused ?? [], toBin: true))
        }
    }

    /// What goes to the Bin, how many of the items asked for cannot go, and that Restore brings all of it back.
    private static func binMessage(takes: String, refused: String?) -> String {
        if let refused {
            return text("confirm.messageBinRefused", "\(takes) \(refused) Restore brings back all of it.")
        }
        return text("confirm.messageBin", "\(takes) Restore brings back all of it.")
    }

    /// What an empty of the Bin deletes: the items the list shows, and where the Bin holds more, that those stay.
    static func binEmptyTakes(count: Int, hasMore: Bool) -> String {
        hasMore
            ? text(
                "confirm.binEmptyShown",
                "The \(count) items shown are deleted permanently. Items the list hasn’t shown yet stay in the Bin.")
            : text("confirm.binEmptyAll", "The \(count) items in the Bin are deleted permanently.")
    }

    /// What goes to the Bin with a collection, as the server's preview names it, and that the rest of it stays.
    ///
    /// Without a preview, because the Marfa cannot be reached, it says so and claims nothing.
    static func collectionTakes(_ preview: DeletePreview?, names: TypeNames) -> String {
        guard let preview else { return collectionUnreachable.string }
        let count = preview.othersCount
        if count == 0 { return collectionNothingElse.string }
        if preview.takenIsWhole, preview.countIsExact, let list = takenList(preview.taken, names: names) {
            return count == 1
                ? text("confirm.collectionListedOne", "\(list) also goes to the Bin. Everything else in it stays.")
                : text("confirm.collectionListedMany", "\(list) also go to the Bin. Everything else in it stays.")
        }
        if !preview.countIsExact {
            return text(
                "confirm.collectionUpTo", "Up to \(count) other items also go to the Bin. Everything else in it stays.")
        }
        return text("confirm.collectionOthers", "\(count) other items also go to the Bin. Everything else in it stays.")
    }

    /// How many of the items asked for cannot be moved to the Bin, or deleted from it, and the first reason.
    private static func refusedNote(_ refused: [BatchResult.Failure], toBin: Bool) -> String? {
        guard let first = refused.first else { return nil }
        return toBin
            ? text("confirm.refusedToBin", "\(refused.count) of the items can’t be moved to the Bin. \(first.reason)")
            : text("confirm.refusedPurge", "\(refused.count) of the items can’t be deleted. \(first.reason)")
    }

    /// What goes to the Bin with the items named: by type where the server listed every one, else how many.
    private static func deleteTakes(_ confirmation: DeleteFlow.Confirmation, names: TypeNames) -> String {
        guard let preview = confirmation.preview else {
            return confirmation.ids.count == 1 ? itemsUnreachableOne.string : itemsUnreachableMany.string
        }
        let count = preview.othersCount
        if count == 0 { return itemsNothingElse.string }
        if preview.takenIsWhole, preview.countIsExact, let list = takenList(preview.taken, names: names) {
            return count == 1
                ? text("confirm.itemsListedOne", "\(list) also goes to the Bin.")
                : text("confirm.itemsListedMany", "\(list) also go to the Bin.")
        }
        if !preview.countIsExact { return text("confirm.itemsUpTo", "Up to \(count) other items also go to the Bin.") }
        return text("confirm.itemsOthers", "\(count) other items also go to the Bin.")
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
            text("confirm.typeCount", "\(count) \(count == 1 ? names.label(type) : names.plural(type))")
        }
        if unnamed > 0 {
            parts.append(parts.isEmpty ? itemCount(unnamed) : text("confirm.otherItems", "\(unnamed) other items"))
        }
        return parts.formatted(.list(type: .and))
    }

    // MARK: Lists
    /// The heading over the rows of one day in a list grouped by day: `Tuesday 1 December` for a day of the week before.
    static func dayHeading(_ group: DayGroup) -> String {
        switch group {
        case .today: today.string
        case .yesterday: yesterday.string
        case .earlier: earlier.string
        case .day(let date): date.formatted(.dateTime.weekday(.wide).day().month(.wide))
        }
    }

    /// The label over a column, and its name in the Columns menu.
    static func columnName(_ column: ListColumn) -> String {
        switch column {
        case .type: typeGroup.string
        case .source: source.string
        case .tier: tier.string
        }
    }

    /// The label over the column of dates, which follows the order the list is in.
    static func dateColumn(_ sort: SortChoice) -> String {
        switch sort {
        case .created: created.string
        case .edited: edited.string
        case .date: date.string
        case .lastActivity: DesignWords.sortLastActivity.string
        }
    }

    /// The name of a field in the filter editor.
    static func filterField(_ field: FilterCondition.Field) -> String {
        switch field {
        case .tier: tier.string
        case .tag: filterTag.string
        case .type: typeGroup.string
        case .part: filterParts.string
        }
    }

    // MARK: States
    static func emptyPlace(_ place: Place) -> String {
        switch place {
        case .bin: emptyBin.string
        case .feed: emptyFeed.string
        case .library: emptyLibrary.string
        default: emptyElsewhere.string
        }
    }

    static func linkNotice(_ link: LinkState) -> String? {
        switch link {
        case .online: nil
        case .connecting: linkConnecting.string
        case .offline: linkOffline.string
        case .stopped: linkStopped.string
        case .signInRefused: linkSignInRefused.string
        }
    }

    static func reason(_ error: any Error) -> String {
        ErrorWords.reason(for: error)
    }

    static func stateName(_ state: ItemState) -> String {
        switch state {
        case .active: ""
        case .archived: DesignWords.archived.string
        case .trashed: stateInBin.string
        case .revoked: stateRevoked.string
        }
    }

    // MARK: Files and links
    static func filesAdded(_ count: Int) -> String { text("files.added", "Added \(count) files.") }

    static func filesNotAdded(failed: Int, of total: Int) -> String {
        text("files.notAdded", "\(failed) of \(total) files could not be added.")
    }

    // MARK: Changing a property and picking a tag
    static func addAsNewTag(_ name: String) -> String { text("property.addAsNewTag", "Add “\(name)” as a New Tag") }

    static func notAccepted(_ reason: String) -> String { text("property.notAccepted", "Not accepted: \(reason)") }

    /// What a property's control says when the item changed under it: the value it holds now, or that it holds none,
    /// and how the person replaces it.
    static func changedElsewhere(_ now: String?, how: PropertyEditModel.Resend) -> String {
        switch (how, now) {
        case (.typed, let now?):
            text(
                "property.changedTypedNow",
                "Changed elsewhere to “\(now)”. Press Return to replace it, or Esc to leave it.")
        case (.typed, nil): changedTypedNone.string
        case (.chosen, let now?):
            text("property.changedChosenNow", "Changed elsewhere to “\(now)”. Click Send Again to replace it.")
        case (.chosen, nil): changedChosenNone.string
        case (.setAside, let now?):
            text("property.changedSetAsideNow", "Changed elsewhere to “\(now)”. Click Try Again to replace it.")
        case (.setAside, nil): changedSetAsideNone.string
        }
    }

    /// What a property's control says when every rewrite met a newer version of the item, though the property itself
    /// did not change, and how the person tries again.
    static func keptChanging(how: PropertyEditModel.Resend) -> String {
        switch how {
        case .typed: keptChangingTyped.string
        case .chosen: keptChangingChosen.string
        case .setAside: keptChangingSetAside.string
        }
    }

    /// Under the Add Tag sheet's picker, when too many items are selected to read which tags they carry.
    static func tagsNotMarked(_ most: Int) -> String {
        text(
            "property.tagsNotMarked",
            "Tags aren’t marked for more than \(most) items, so choosing a tag adds it to all of them.")
    }

    /// A property of a named item, as a quit or a close names a value it could not save.
    static func propertyOfItem(_ label: String, _ item: String) -> String {
        text("property.propertyOfItem", "\(label) in “\(item)”")
    }

    /// The heading of a change that could not be saved after its control went.
    static func propertyNotSaved(_ label: String, _ item: String) -> String {
        text("property.propertyNotSaved", "\(label) in “\(item)” was not saved.")
    }

    /// A tag write under way, as a quit or a report names it when the tag cannot be added.
    static func addingTag(_ name: String) -> String { text("property.addingTag", "Adding the tag “\(name)”") }

    /// A tag write under way, as a quit or a report names it when the tag cannot be taken off.
    static func removingTag(_ name: String) -> String { text("property.removingTag", "Removing the tag “\(name)”") }

    static func tagProblem(_ problem: TagName.Problem) -> String {
        switch problem {
        case .tooLong: text("property.tagTooLong", "A tag can be at most \(TagName.longest) characters.")
        case .dotSegment: tagDotSegment.string
        case .favourite: tagFavorite.string
        }
    }

    static func requiredProperty(_ label: String) -> String {
        text("property.requiredProperty", "\(label) is required, so it cannot be left empty.")
    }

    static func entryProblem(_ problem: any Error) -> String {
        switch problem as? PropertyEntryProblem {
        case .notANumber: entryNotANumber.string
        case .notWhole: entryNotWhole.string
        case .notAnAddress: entryNotAnAddress.string
        case .notAnEmail: entryNotAnEmail.string
        case nil: entryUnusable.string
        }
    }

    // MARK: A window whose Marfa is not open
    static func opening(_ address: String) -> String { text("closed.opening", "Opening \(address)…") }

    static func cantReach(_ address: String) -> String { text("closed.cantReach", "Can’t reach \(address)") }
}
