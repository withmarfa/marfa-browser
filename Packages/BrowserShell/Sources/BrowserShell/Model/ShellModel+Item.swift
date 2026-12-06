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
    var copyLink: () -> Void
    /// `nil` where the page is already a window of its own.
    var openInWindow: (() -> Void)?
    /// `nil` where the page cannot ask the question that deleting asks.
    var moveToBin: (() -> Void)?
}

extension ShellModel {
    /// The actions for the open item `id`, whatever the list has selected.
    func itemActions(for id: String) -> ItemPageActions {
        ItemPageActions(
            close: { [self] in closeItem() },
            putBack: { [self] in Task { await apply(.restore, to: [id]) } },
            setTier: { [self] tier in Task { await apply(.setTier(tier), to: [id]) } },
            setArchived: { [self] archived in Task { await apply(archived ? .archive : .unarchive, to: [id]) } },
            copyLink: { [self] in
                guard let url = appLink(of: id) else {
                    showProblem(Words.noLink)
                    return
                }
                Pasteboard.copy(url.absoluteString)
                showNotice(Words.linkCopied)
            },
            openInWindow: { [self] in open(id, as: .ownWindow) },
            moveToBin: { [self] in requestDelete([id]) }
        )
    }
}
