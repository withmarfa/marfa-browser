import BrowserCore
import Foundation
import Marfa

/// What the item page asks to be done, for the page to call without knowing the model or the backend.
///
/// Every closure goes through the paths the shell already has to the data layer.
struct ItemPageActions {
    var close: () -> Void
    var putBack: () -> Void
    var setTier: (Tier) -> Void
    var setArchived: (Bool) -> Void
    /// Adds the favourite tag to the item or takes it off, and returns once the change has been made.
    var setFavourite: (Bool) async -> Void
    /// Opens another item from the panel, or `nil` where the page has no way to.
    var openItem: ((String) -> Void)?
    var copyLink: () -> Void
    /// What the Share menu hands to another app, or `nil` while the item has no link.
    var shareLink: URL?
    /// `nil` where the page is already a window of its own.
    var openInWindow: (() -> Void)?
    /// `nil` where the page cannot ask the question that deleting asks.
    var moveToBin: (() -> Void)?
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
    /// The actions for the open item `id`, whatever the list has selected.
    func itemActions(for id: String) -> ItemPageActions {
        ItemPageActions(
            close: { [self] in closeItem() },
            putBack: { [self] in Task { await apply(.restore, to: [id]) } },
            setTier: { [self] tier in Task { await apply(.setTier(tier), to: [id]) } },
            setArchived: { [self] archived in Task { await apply(archived ? .archive : .unarchive, to: [id]) } },
            setFavourite: { [self] on in
                await apply(on ? .addTag(ItemDetail.favouriteTag) : .removeTag(ItemDetail.favouriteTag), to: [id])
            },
            openItem: { [self] other in open(other) },
            copyLink: { [self] in
                if ItemPageActions.copyAppLink(instanceID: instanceID, itemID: id) {
                    showNotice(Words.linkCopied)
                } else {
                    showProblem(Words.noLink)
                }
            },
            shareLink: shareLink(of: id),
            openInWindow: { [self] in open(id, as: .ownWindow) },
            moveToBin: { [self] in requestDelete([id]) }
        )
    }
}
