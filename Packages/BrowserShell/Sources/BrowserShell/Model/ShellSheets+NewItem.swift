import BrowserCore
import Foundation

/// Leaving a new item's page that holds words: what the person was doing, which goes ahead once they discard the
/// words, and what happens when they keep editing.
struct NewItemLeave: Identifiable {
    let id = UUID()
    let goAhead: @MainActor () -> Void
    let stay: @MainActor () -> Void
}

extension ShellSheets {
    // MARK: Showing the page

    /// Shows a new item's page for `draft`, asking first when another page holds words.
    ///
    /// - Parameters:
    ///   - start: What the page started from, so the page knows what the person typed.
    ///   - names: The names of the collections and the parent the draft names, by ID.
    func show(draft: NewItemDraft, start: NewItemDraft, names: [String: String]) {
        let newPage = NewItemModel(
            draft: draft, start: start, names: names, typeName: marfa.catalog.typeNames.label(draft.type),
            maker: backend,
            unsaved: services.unsavedText)
        let shown = leaveNewItem(
            then: { [weak self] in self?.show(newPage) },
            // The words stay listed and are reported, as when a page's window closes.
            otherwise: { newPage.letGo() })
        if shown { show(newPage) }
    }

    private func show(_ newPage: NewItemModel) {
        window.hidePalette()
        newItem = newPage
    }

    /// Whether a new item's page fills the page, or sits beside the list where items open there: where the item will
    /// show once it is added.
    var newItemFillsPage: Bool {
        page.listing == nil || services.preferences.itemOpening != .besideList
    }

    // MARK: Leaving the page

    /// Leaves a new item's page before `action`: at once when it holds nothing typed or its item exists, and otherwise
    /// only after the person chooses Discard, with Keep Editing the default.
    ///
    /// While Add runs, nothing is asked, because Discard can't stop the create: `action` waits for the Add. Once the
    /// item exists, the page goes and `action` goes ahead; when the Add fails, the page stays with why, as Keep Editing
    /// leaves it. A newer leave replaces one still waiting, which then stays.
    ///
    /// - Parameter otherwise: What happens when the person keeps editing, or the Add a leave waits for fails.
    /// - Returns: Whether the page is gone, or was not there, so `action` can go ahead now.
    @discardableResult
    func leaveNewItem(then action: @escaping @MainActor () -> Void, otherwise: @escaping @MainActor () -> Void = {})
        -> Bool
    {
        guard let shown = newItem else { return true }
        if shown.isAdding {
            newItemLeaveAfterAdd?.stay()
            newItemLeaveAfterAdd = NewItemLeave(goAhead: action, stay: otherwise)
            return false
        }
        guard shown.holdsWords, shown.made == nil else {
            shown.discard()
            newItem = nil
            return true
        }
        newItemLeave?.stay()
        newItemLeave = NewItemLeave(goAhead: action, stay: otherwise)
        return false
    }

    /// Cancel or Esc on the page, which does nothing while the page is locked.
    func cancelNewItem() {
        guard newItem?.canCancel != false else { return }
        leaveNewItem(then: {})
    }

    /// Discard, in the question: the page goes, keeping nothing, and what the person was doing goes ahead.
    func discardNewItem() {
        guard let leave = newItemLeave else { return }
        newItemLeave = nil
        newItem?.discard()
        newItem = nil
        leave.goAhead()
    }

    /// Keep Editing, in the question, or the question going without an answer.
    func keepEditingNewItem() {
        guard let leave = newItemLeave else { return }
        newItemLeave = nil
        leave.stay()
    }

    /// Discard, when the window closes: the person chose to let the words go.
    func discardNewItemAsWindowCloses() {
        newItem?.discard()
    }
}
