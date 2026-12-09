import BrowserCore
import Foundation

import enum Marfa.Tier

/// Leaving a new item's page that holds words: what the person was doing, which goes ahead once they discard the
/// words, and what happens when they keep editing.
struct NewItemLeave: Identifiable {
    let id = UUID()
    let goAhead: @MainActor () -> Void
    let stay: @MainActor () -> Void
}

extension ShellModel {
    // MARK: Opening the page

    /// New Item (⌘N), New in the bar and the New menu: a new item's page for `type`, or the type shown.
    ///
    /// The page starts from what the person is looking at: the type shown, the collection shown, which the item joins,
    /// and the Feed, where it lands.
    func newItem(type: String? = nil) {
        let type = type ?? newItemType
        var draft = NewItemDraft(type: type, tier: place == .feed ? .feed : .library)
        var names: [String: String] = [:]
        if case .collection(let id) = place {
            // A collection goes in another only beneath it; anything else joins it.
            if type == MarfaTypes.collection { draft.parent = id } else { draft.collections = [id] }
            names[id] = page.collectionName
        }
        show(draft: draft, start: draft, names: names)
    }

    /// Quick Add's Add Text: the page, with the title, type, tier, chips and properties typed there.
    ///
    /// The page holds the words from this call, before anything waits, since Quick Add has let go of them.
    ///
    /// - Parameter names: The names of the collections and the parent the draft names, by ID.
    func newItem(from draft: NewItemDraft, names: [String: String]) {
        closeQuickAdd(fading: false)
        show(draft: draft, start: NewItemDraft(type: draft.type, tier: draft.tier), names: names)
    }

    /// What Quick Add's Add Text does: opens the page with what was typed, only where this model draws pages, and
    /// `nil` elsewhere, so Quick Add offers no Add Text where no page can open.
    var quickAddText: (@MainActor (NewItemDraft, [String: String]) -> Void)? {
        guard showsPages else { return nil }
        return { [weak self] draft, names in self?.newItem(from: draft, names: names) }
    }

    private func show(draft: NewItemDraft, start: NewItemDraft, names: [String: String]) {
        let page = NewItemModel(
            draft: draft, start: start, names: names, typeName: marfa.catalog.typeNames.label(draft.type),
            maker: backend,
            unsaved: services.unsavedText)
        let shown = leaveNewItem(
            then: { [weak self] in self?.show(page) },
            // The words stay listed and are reported, as when a page's window closes.
            otherwise: { page.letGo() })
        if shown { show(page) }
    }

    private func show(_ page: NewItemModel) {
        if palette.isShown { palette.hide(fading: false) }
        newItem = page
    }

    /// Whether a new item's page fills the page, or sits beside the list where items open there: where the item will
    /// show once it is added.
    var newItemFillsPage: Bool {
        page.listing == nil || services.preferences.itemOpening != .besideList
    }

    // MARK: Leaving the page

    /// Whether Back does anything: it goes back, or leaves a new item's page for what showed before it.
    var canGoBack: Bool { navigation.canGoBack || newItem != nil }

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
        guard let page = newItem else { return true }
        if page.isAdding {
            newItemLeaveAfterAdd?.stay()
            newItemLeaveAfterAdd = NewItemLeave(goAhead: action, stay: otherwise)
            return false
        }
        guard page.holdsWords, page.made == nil else {
            page.discard()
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

    // MARK: Adding

    /// Add, or ⌘↩: makes the item, and the page becomes the item's page where it is.
    ///
    /// The item opens in this window, where the page is: in the full pane, or beside the list where items open there.
    /// The page stays over it until the item's row has arrived, so nothing else shows in between.
    ///
    /// A leave asked for while Add ran goes ahead instead, once the item exists, and a notice names the item with Open.
    func addNewItem() async {
        guard let newPage = newItem else { return }
        let made = await newPage.add()
        let leave = newItemLeaveAfterAdd
        newItemLeaveAfterAdd = nil
        guard let made else {
            leave?.stay()
            return
        }
        marfa.recentTypes.made(newPage.type)
        let name = RowText.name(title: newPage.title)
        if let reason = made.parentRefusal { showProblem(Words.addedWithoutParent(name, reason: reason)) }
        guard newItem === newPage else {
            leave?.stay()
            return
        }
        if let leave {
            newItem = nil
            if made.parentRefusal == nil { showNotice(Words.added(name), opens: made.id) }
            leave.goAhead()
            return
        }
        marfa.recent.record(made.id)
        self.page.titleCaretAfterAdd = newPage.titleCaret.map { (made.id, $0) }
        navigation.show(item: made.id)
        sync()
        await rowArrives(made.id)
        if newItem === newPage { newItem = nil }
    }

    /// Waits until the item's row is read, or for as long as ``rowPatience``, whichever is sooner.
    private func rowArrives(_ id: String) async {
        let deadline = ContinuousClock.now + Self.rowPatience
        while page.watcher?.itemID == id, page.watcher?.row == nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// How long the page waits for its item's row after Add before it gives way to the item's page anyway.
    static let rowPatience: Duration = .seconds(1)
}
