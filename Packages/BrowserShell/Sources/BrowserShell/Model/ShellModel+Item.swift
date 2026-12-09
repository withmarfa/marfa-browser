import BrowserCore
import Foundation
import Marfa

/// What the item page asks to be done, for the page to call without knowing the model or the backend.
///
/// Every closure goes through the paths the shell already has to the data layer.
struct ItemPageActions {
    var close: @MainActor @Sendable () -> Void
    var restore: @MainActor @Sendable () -> Void
    var setTier: @MainActor @Sendable (Tier) -> Void
    var setArchived: @MainActor @Sendable (Bool) -> Void
    /// Adds the favourite tag to the item or takes it off, and returns whether the change was made.
    ///
    /// A failure is already said to the person.
    var setFavourite: @MainActor @Sendable (Bool) async -> Bool
    /// Opens another item from the panel, or `nil` where the page has no way to.
    var openItem: (@MainActor @Sendable (String) -> Void)?
    var copyLink: @MainActor @Sendable () -> Void
    /// What the Share menu hands to another app, or `nil` while the item has no link.
    var shareLink: URL?
    /// `nil` where the page is already a window of its own.
    var openInWindow: (@MainActor @Sendable () -> Void)?
    /// `nil` where the page cannot ask the question that deleting asks.
    var moveToBin: (@MainActor @Sendable () -> Void)?
    /// Asks the question that deleting an item in the Bin for good asks.
    var deleteForGood: (@MainActor @Sendable () -> Void)?
}

extension ItemPageActions {
    /// Puts the link that opens the item in this app on the pasteboard, for both windows. `false` when no link can
    /// name the item.
    static func copyAppLink(instanceID: String, itemID: String) -> Bool {
        guard let url = ItemAppLink(instanceID: instanceID, itemID: itemID)?.url else { return false }
        Pasteboard.copy(url.absoluteString)
        return true
    }
}

extension ShellModel {
    /// Adds the favourite tag to an item or takes it off.
    ///
    /// Only a failure is said: the star showing the change is the answer.
    func setFavourite(_ on: Bool, of id: String) async -> Bool {
        await setFavourite(on, of: [id])
    }

    /// Adds the favourite tag to the items or takes it off, and says only a failure.
    ///
    /// The caller fixes `ids` before the task that calls this starts, so the person's selection changing meanwhile
    /// changes nothing.
    func setFavourite(_ on: Bool, of ids: [String]) async -> Bool {
        let tag = ItemDetail.favouriteTag
        let result = await backend.apply(on ? .addTag(tag) : .removeTag(tag), to: ids)
        guard let first = result.failures.first else { return true }
        showProblem(Words.failure(first.reason, count: result.failures.count, of: ids.count))
        return false
    }

    /// The actions for the open item `id`, whatever the list has selected.
    ///
    /// An item's own window has no way to open its own item in a window.
    func itemActions(for id: String) -> ItemPageActions {
        // An item only the Bin lists stays in this window, which knows the Bin's row of an item the copy does not hold.
        let openInWindow: (@MainActor @Sendable () -> Void)? =
            canOpenInWindow(id) ? { @MainActor [self] in open(id, as: .ownWindow) } : nil
        var actions = ItemPageActions(
            close: { [self] in closeItem() },
            restore: { [self] in Task { await apply(.restore, to: [id]) } },
            setTier: { [self] tier in Task { await apply(.setTier(tier), to: [id]) } },
            setArchived: { [self] archived in Task { await apply(archived ? .archive : .unarchive, to: [id]) } },
            setFavourite: { [self] on in await setFavourite(on, of: id) },
            openItem: { [self] other in open(other) },
            copyLink: { [self] in
                if ItemPageActions.copyAppLink(instanceID: instanceID, itemID: id) {
                    showNotice(Words.linkCopied)
                } else {
                    showProblem(Words.noLink)
                }
            },
            shareLink: shareLink(of: id),
            openInWindow: openInWindow,
            moveToBin: { [self] in deletes.requestMoveToBin([id]) },
            deleteForGood: { [self] in deletes.requestPurge([id]) }
        )
        if windowItem != nil {
            actions.openInWindow = nil
        }
        return actions
    }
}
