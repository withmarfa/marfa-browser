import BrowserCore
import Foundation
import Observation

/// Quick Add, for a browser window and for the panel over another app.
///
/// It holds the Quick Add that shows, how it goes, and what it does once it made an item. It reads the open Marfa from
/// the ``MarfaModel`` and the window only through ``Window``, so it works the same where there is no window.
@MainActor
@Observable
final class QuickAddHost {
    /// What the host needs of the window it is for, or of the app where there is none.
    struct Window {
        /// Opens an item in the way given or the person's own.
        var open: @MainActor (_ itemID: String, _ opening: ItemOpening?) -> Void
        /// Tells the person of a problem.
        var tell: @MainActor (_ problem: String) -> Void
        /// Shows a notice, naming the item it offers to open; the panel shows none.
        var say: @MainActor (_ text: String, _ opens: String) -> Void = { _, _ in }
        /// Opens a new item's page with what was typed; `nil` where no page can open, so Quick Add offers no Add Text.
        var addText: (@MainActor (NewItemDraft, _ names: [String: String]) -> Void)?
        /// What `@` offers before anything is typed: the collection and the item shown.
        var offers: @MainActor () -> [QuickAddModel.Offer] = { [] }
        /// The types the window's list is narrowed to.
        var narrowedTypes: @MainActor () -> [String] = { [] }
        /// Notes what holds the keyboard as Quick Add opens.
        var noteKeyboard: @MainActor () -> Void = {}
    }

    /// Quick Add, while it shows.
    private(set) var quickAdd: QuickAddModel?
    /// Whether Quick Add fades as it goes: on Esc it does, and after Add it goes at once.
    private(set) var fadesOut = true

    private let marfa: MarfaModel
    private let window: Window
    /// The palette that shares the window with this host: only one of the two shows.
    @ObservationIgnored weak var palette: PaletteHost?

    init(marfa: MarfaModel, window: Window) {
        self.marfa = marfa
        self.window = window
    }

    /// Shows Quick Add (⇧⌘N) for a new item of `type`, or of the type shown.
    ///
    /// Quick Add already showing stays as it is, with what was typed. The palette closes at once, so only one shows.
    func show(type: String? = nil) {
        guard quickAdd == nil else { return }
        window.noteKeyboard()
        palette?.close()
        fadesOut = true
        let backend = marfa.backend
        let place = marfa.services.navigation.place
        quickAdd = QuickAddModel(
            type: type ?? typeShown, tier: NewItemType.tier(for: place), types: marfa.catalog.types,
            tags: marfa.catalog.tags, recent: marfa.recentTypes, offers: window.offers(), maker: backend,
            search: backend,
            unsaved: marfa.services.unsavedText,
            onAdded: { [weak self] made, draft, open in self?.added(made, from: draft, open: open) },
            onClose: { [weak self] in self?.close(fading: true) },
            onAddText: window.addText)
    }

    /// Quick Add goes: with a fade on Esc, and at once after Add, as the person moves on.
    func close(fading: Bool) {
        fadesOut = fading
        quickAdd = nil
    }

    /// Takes Quick Add away at once without cancelling it, after it let go of what was typed.
    func drop() {
        close(fading: false)
    }

    /// The type a new item is made as where the person is now.
    var typeShown: String {
        NewItemType.shown(
            place: marfa.services.navigation.place, narrowed: window.narrowedTypes(), types: marfa.catalog.types)
    }

    /// Quick Add made an item: it opens when the person asked, and otherwise a notice says so with Open.
    private func added(_ made: MadeItem, from draft: NewItemDraft, open shouldOpen: Bool) {
        close(fading: false)
        let name = RowText.name(title: draft.title)
        if let reason = made.parentRefusal {
            window.tell(Words.addedWithoutParent(name, reason: reason))
        } else if !shouldOpen {
            window.say(Words.added(name), made.id)
        }
        if shouldOpen { window.open(made.id, ItemOpening.afterMaking(marfa.services.preferences.itemOpening)) }
    }
}

extension ItemOpening {
    /// How a new item opens: beside the list where items open there, and otherwise in the full pane.
    static func afterMaking(_ setting: ItemOpening) -> ItemOpening {
        setting == .besideList ? .besideList : .fullPane
    }
}
