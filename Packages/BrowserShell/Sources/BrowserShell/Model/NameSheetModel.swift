import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// What a small sheet asks for: one line of text, for one thing to be named or added.
enum NameSheetKind: Hashable, Identifiable {
    case saveAsView
    /// A view of every item that meets the conditions the sheet holds beside its name.
    case newView
    case newCollection
    /// A collection the new item on its page joins once it is made.
    case newCollectionToJoin
    /// A new name for the collection `id`, which starts as the name it has at `version`, the version it renames.
    case renameCollection(id: String, current: String, version: Int64)
    /// A page Marfa saves as a bookmark.
    case addWebAddress

    var id: Self { self }

    var title: String {
        switch self {
        case .saveAsView: DesignWords.saveAsView.string
        case .newView: Words.newView.string
        case .newCollection, .newCollectionToJoin: Words.newCollection.string
        case .renameCollection: Words.renameCollection.string
        case .addWebAddress: Words.addWebAddress.string
        }
    }

    var message: String? {
        switch self {
        case .saveAsView: Words.saveAsViewMessage.string
        case .newView: Words.newViewMessage.string
        case .addWebAddress: Words.addWebAddressMessage.string
        case .newCollection, .newCollectionToJoin, .renameCollection: nil
        }
    }

    var placeholder: String {
        switch self {
        case .saveAsView, .newView, .newCollection, .newCollectionToJoin, .renameCollection: Words.name.string
        case .addWebAddress: Words.webAddress.string
        }
    }

    /// The words of the main button.
    var mainButton: String {
        switch self {
        case .saveAsView: Words.save.string
        case .newView, .newCollection, .newCollectionToJoin: Words.create.string
        case .renameCollection: DesignWords.rename.string
        case .addWebAddress: DesignWords.add.string
        }
    }

    /// The text the field holds when the sheet opens.
    var startingText: String {
        if case .renameCollection(_, let current, _) = self { current } else { "" }
    }

    /// What the field holds, without the spaces and line breaks around it.
    static func cleaned(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the text is ready to save: there is something in it that differs from the starting text, and a web
    /// address is one.
    func accepts(_ text: String) -> Bool {
        let text = Self.cleaned(text)
        guard !text.isEmpty, isChanged(text) else { return false }
        return self != .addWebAddress || WebAddress(typed: text) != nil
    }

    /// The address a web address sheet saves, where it differs from what was typed, or `nil`.
    func note(for text: String) -> String? {
        guard self == .addWebAddress, let address = WebAddress(typed: text),
            address.url.absoluteString != Self.cleaned(text)
        else { return nil }
        return Words.savesAs(address.url.absoluteString)
    }

    /// Whether the text says something the starting text does not, so there is something to save.
    func isChanged(_ text: String) -> Bool {
        Self.cleaned(text) != Self.cleaned(startingText)
    }

    /// Why a line the person has typed cannot be saved yet, or `nil`.
    ///
    /// An empty field has no reason: its button is unavailable.
    func problem(with text: String) -> String? {
        let text = Self.cleaned(text)
        guard self == .addWebAddress, !text.isEmpty, WebAddress(typed: text) == nil else { return nil }
        return Words.notAWebAddress.string
    }
}

/// What a small sheet saves: its cleaned text, and for New View the items its conditions select.
struct NameSheetEntry: Equatable {
    let text: String
    let query: ItemQuery?
}

/// What a web address sheet does about a bookmark that already holds the address typed.
struct HeldBookmarks {
    /// The bookmark that holds the address, or `nil` where none does or the copy cannot say.
    var find: @MainActor (_ text: String) async -> NamedItem?
    /// Opens the bookmark with the ID.
    var open: @MainActor (_ id: String) -> Void
}

/// A small sheet's text, from the moment it opens to the moment it saves or is cancelled.
///
/// The text is a Marfa write that has not been made, so the sheet registers with ``UnsavedText`` while it is open: a
/// quit or a sign-out saves it first, and stops if it cannot. A save already under way when they ask is waited for.
/// Cancelling keeps nothing, and so does a dismissal the person chooses, such as Escape. A save that fails leaves the
/// sheet open with what was typed and why it failed.
///
/// A sheet the app takes away, such as with its window, saves what it holds as it goes. What it cannot keep stays
/// registered and is reported with the text, so nothing typed is dropped.
///
/// New View holds conditions beside its name, which start empty, so the view lists every item until one is given.
///
/// A web address that a bookmark holds already is said so at the first Add, which saves nothing; Add Another then
/// adds it, and Open Bookmark opens that bookmark and keeps nothing. A quit or the sheet going adds no second bookmark
/// for an address held already, since the Marfa holds it.
@MainActor
@Observable
final class NameSheetModel: SheetText {
    let kind: NameSheetKind
    var text: String
    /// The conditions New View's items meet, or `nil` for a sheet that holds only a line of text.
    var conditions: FilterDraft?
    /// Why the last save failed, in words to show.
    private(set) var failure: String?
    private(set) var isSaving = false

    /// Saves the entry under the idempotency key, and gives the reason when it could not.
    @ObservationIgnored private let save: @MainActor (NameSheetEntry, String) async -> String?
    @ObservationIgnored private let close: @MainActor () -> Void
    @ObservationIgnored private let unsaved: UnsavedText
    @ObservationIgnored private var registration: UnsavedText.Registration?
    /// Whether the sheet's view is shown, so a save that lands after it went closes no other sheet.
    @ObservationIgnored private var isShown = false
    /// The save under way, which a quit waits for.
    @ObservationIgnored private var saving: Task<String?, Never>?
    /// The entry last sent and its idempotency key, which a retry of the same entry sends again.
    ///
    /// The key is an item ID, so a sheet that makes an item makes it with that ID.
    @ObservationIgnored private var sent: (entry: NameSheetEntry, key: String)?
    @ObservationIgnored private let held: HeldBookmarks?
    /// The bookmark found holding the text last checked, and that text.
    private var found: (text: String, bookmark: NamedItem)?

    init(
        _ kind: NameSheetKind, unsaved: UnsavedText, held: HeldBookmarks? = nil,
        save: @escaping @MainActor (NameSheetEntry, String) async -> String?, close: @escaping @MainActor () -> Void
    ) {
        self.kind = kind
        if kind == .newView { conditions = FilterDraft(ListNarrowing()) }
        self.unsaved = unsaved
        self.held = held
        self.save = save
        self.close = close
        text = kind.startingText
    }

    /// Whether the main button is available: the text is one the sheet takes, and every condition New View holds has
    /// its value.
    var canSubmit: Bool { kind.accepts(text) && !isSaving && conditions?.isComplete != false }

    /// The bookmark that already holds the address in the field, once Add has found it.
    var duplicate: NamedItem? {
        guard let found, found.text == NameSheetKind.cleaned(text) else { return nil }
        return found.bookmark
    }

    /// What to say under the field: why the last save failed, why the text cannot be saved, or that a bookmark
    /// holds the address already.
    var message: String? { failure ?? kind.problem(with: text) ?? duplicate.map { Words.bookmarkHeld($0.title) } }

    /// What to say under the field that is not a problem: the address the sheet saves.
    var note: String? { message == nil ? kind.note(for: text) : nil }

    /// The words of the main button.
    var mainButton: String { duplicate == nil ? kind.mainButton : Words.addAnother.string }

    /// Adds the sheet to the list of text fields that write Marfa data.
    ///
    /// It does nothing while the sheet is on the list.
    func appear() {
        isShown = true
        guard registration == nil else { return }
        // Held strongly: the text must outlive the sheet until it is kept or reported.
        registration = unsaved.register(kind.title) { await self.flush() }
    }

    /// The sheet's view went: it saves what it holds, and what it cannot keep is reported and stays on the list.
    ///
    /// After Cancel, the main button or a dismissal the person chose, the sheet is off the list already, and this does
    /// nothing.
    @discardableResult
    func disappear() -> Task<Void, Never>? {
        isShown = false
        guard let registration else { return nil }
        self.registration = nil
        return unsaved.letGo(
            registration,
            text: { [kind, text] in
                NameSheetKind.cleaned(text).isEmpty || !kind.isChanged(text) ? nil : NameSheetKind.cleaned(text)
            })
    }

    /// Saves, and closes the sheet when it is saved.
    ///
    /// A web address a bookmark holds already is not saved until Add is chosen again for the same address.
    func submit() async {
        guard canSubmit else { return }
        let cleaned = NameSheetKind.cleaned(text)
        if let held, duplicate == nil {
            isSaving = true
            let bookmark = await held.find(cleaned)
            isSaving = false
            guard NameSheetKind.cleaned(text) == cleaned else { return }
            if let bookmark {
                failure = nil
                found = (cleaned, bookmark)
                return
            }
        }
        if let reason = await write(cleaned) { failure = reason } else { finish() }
    }

    /// Open Bookmark: opens the bookmark that holds the address, and keeps nothing, as Cancel.
    func openDuplicate() {
        guard let bookmark = duplicate, let held else { return }
        cancel()
        held.open(bookmark.id)
    }

    /// Closes the sheet and keeps nothing.
    func cancel() {
        text = ""
        failure = nil
        finish()
    }

    /// The person dismissed the sheet other than by its buttons, such as with Escape: it keeps nothing, as Cancel.
    ///
    /// A save already under way is not taken back, so the sheet stays on the list and its view going waits for the
    /// save and reports what it cannot keep.
    func dismissedByPerson() {
        guard saving == nil else { return }
        cancel()
    }

    /// Saves what the field holds because the app is about to quit or sign out, or the sheet went.
    ///
    /// A save under way is waited for, and its failure stops the quit.
    private func flush() async -> FlushOutcome {
        if let saving { return Self.outcome(await saving.value) }
        guard !NameSheetKind.cleaned(text).isEmpty, kind.isChanged(text) else { return .nothingToSave }
        if let problem = kind.problem(with: text) { return .failed(reason: problem) }
        if let held, await held.find(NameSheetKind.cleaned(text)) != nil {
            finish()
            return .kept
        }
        guard let reason = await write(NameSheetKind.cleaned(text)) else {
            finish()
            return .kept
        }
        failure = reason
        return .failed(reason: reason)
    }

    private static func outcome(_ reason: String?) -> FlushOutcome {
        reason.map { .failed(reason: $0) } ?? .kept
    }

    /// The items New View's conditions select, as every list asks Marfa for them, or `nil` for any other sheet.
    ///
    /// It leaves out no attached item or comment: a view selects only what its conditions say.
    var query: ItemQuery? {
        conditions.flatMap { PlaceQuery.everyItem(narrowing: $0.applied(to: ListNarrowing())) }
    }

    private func write(_ cleaned: String) async -> String? {
        let entry = NameSheetEntry(text: cleaned, query: query)
        let key = (sent?.entry == entry ? sent?.key : nil) ?? ItemID.make()
        sent = (entry, key)
        isSaving = true
        failure = nil
        let task = Task { await save(entry, key) }
        saving = task
        let reason = await task.value
        saving = nil
        isSaving = false
        return reason
    }

    private func finish() {
        text = ""
        if let registration { unsaved.unregister(registration) }
        registration = nil
        if isShown { close() }
    }
}
