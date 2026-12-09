import BrowserCore
import Foundation

import enum Marfa.Tier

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
        sheets.show(draft: draft, start: draft, names: names)
    }

    /// Quick Add's Add Text: the page, with the title, type, tier, chips and properties typed there.
    ///
    /// The page holds the words from this call, before anything waits, since Quick Add has let go of them.
    ///
    /// - Parameter names: The names of the collections and the parent the draft names, by ID.
    func newItem(from draft: NewItemDraft, names: [String: String]) {
        closeQuickAdd(fading: false)
        sheets.show(draft: draft, start: NewItemDraft(type: draft.type, tier: draft.tier), names: names)
    }

    /// What Quick Add's Add Text does: opens the page with what was typed, only where this model draws pages, and
    /// `nil` elsewhere, so Quick Add offers no Add Text where no page can open.
    var quickAddText: (@MainActor (NewItemDraft, [String: String]) -> Void)? {
        guard showsPages else { return nil }
        return { [weak self] draft, names in self?.newItem(from: draft, names: names) }
    }

    /// Whether Back does anything: it goes back, or leaves a new item's page for what showed before it.
    var canGoBack: Bool { navigation.canGoBack || sheets.newItem != nil }

    // MARK: Adding

    /// Add, or ⌘↩: makes the item, and the page becomes the item's page where it is.
    ///
    /// The item opens in this window, where the page is: in the full pane, or beside the list where items open there.
    /// The page stays over it until the item's row has arrived, so nothing else shows in between.
    ///
    /// A leave asked for while Add ran goes ahead instead, once the item exists, and a notice names the item with Open.
    func addNewItem() async {
        guard let newPage = sheets.newItem else { return }
        let made = await newPage.add()
        let leave = sheets.newItemLeaveAfterAdd
        sheets.newItemLeaveAfterAdd = nil
        guard let made else {
            leave?.stay()
            return
        }
        marfa.recentTypes.made(newPage.type)
        let name = RowText.name(title: newPage.title)
        if let reason = made.parentRefusal { showProblem(Words.addedWithoutParent(name, reason: reason)) }
        guard sheets.newItem === newPage else {
            leave?.stay()
            return
        }
        if let leave {
            sheets.newItem = nil
            if made.parentRefusal == nil { showNotice(Words.added(name), opens: made.id) }
            leave.goAhead()
            return
        }
        marfa.recent.record(made.id)
        self.page.titleCaretAfterAdd = newPage.titleCaret.map { (made.id, $0) }
        navigation.show(item: made.id)
        sync()
        await rowArrives(made.id)
        if sheets.newItem === newPage { sheets.newItem = nil }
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
