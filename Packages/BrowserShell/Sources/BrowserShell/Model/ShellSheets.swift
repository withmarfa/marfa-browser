import BrowserCore
import Foundation
import Marfa
import Observation

/// Every sheet and prompt one window shows over its page: the info panel and its tag picker, the small name sheets, the
/// Add Tag sheet, Change Type, a new item's page and its leave question, and the Add Files dialog.
///
/// What a sheet needs of the window it is in, it reads through ``Window`` when it opens or answers, so a sheet's save
/// holds the backend and the values it writes, never the window's model, because it can run after the window has gone.
@MainActor
@Observable
final class ShellSheets {
    /// What the sheets need from the window they are in.
    struct Window {
        /// The items an action applies to.
        var targets: @MainActor () -> [String] = { [] }
        /// The item the window's item commands change when it is open, which the info panel then shows.
        var openItemID: @MainActor () -> String? = { nil }
        /// Closes the palette, which a new item's page replaces.
        var hidePalette: @MainActor () -> Void = {}
        /// Says what became of an action on items, as the window's other actions do.
        var report: @MainActor (_ result: BatchResult, _ action: ItemAction, _ ids: [String]) -> Void = { _, _, _ in }
        /// Goes to a place the sheet made.
        var go: @MainActor (_ place: Place) -> Void = { _ in }
        /// Opens an item the person just added, as a new item opens.
        var openAdded: @MainActor (_ id: String) -> Void = { _ in }
        /// Opens an item the window already shows elsewhere, as items open.
        var open: @MainActor (_ id: String) -> Void = { _ in }
        /// Says something to the person.
        var tell: @MainActor (String) -> Void = { _ in }
        /// Says something went wrong.
        var tellProblem: @MainActor (String) -> Void = { _ in }
    }

    let marfa: MarfaModel
    /// What the window shows of its place, which a sheet reads when it opens: the query a view is saved from, and the
    /// collection shown.
    let page: PageModel
    let window: Window

    var infoPanelShown = false
    /// The small sheet that is open, if one is.
    var nameSheet: NameSheetKind?
    /// The items the Add Tag sheet's tag picker changes, while it is open.
    var tagSheet: TagSheetTarget?
    /// Whether the open item's panel shows its tag picker.
    var panelTagPickerShown = false
    /// The item the Change Type sheet is open for, if it is.
    var changeTypeTarget: ChangeTypeTarget?
    /// A new item's page, while it shows.
    var newItem: NewItemModel?
    /// Leaving a new item's page that holds words, while the person is asked whether to discard them.
    var newItemLeave: NewItemLeave?
    /// Leaving a new item's page while its Add runs, which waits for the Add to finish.
    @ObservationIgnored var newItemLeaveAfterAdd: NewItemLeave?
    /// The files chosen or dropped, while the dialog that adds them shows.
    ///
    /// While it shows, the dialog is work a quit waits for (``UnsavedText/registerWork(_:outOfTime:finish:)``): a quit
    /// waits for files being added, and stops with why while files chosen are not added.
    var addingFiles: AddFilesModel? {
        didSet {
            guard addingFiles !== oldValue else { return }
            if let filesUnderWay { services.unsavedText.unregister(filesUnderWay) }
            filesUnderWay = addingFiles.map { dialog in
                services.unsavedText.registerWork(Words.addFilesWork.string, outOfTime: Words.filesStillAdding.string) {
                    [weak dialog] in
                    await dialog?.finished() ?? .nothingToSave
                }
            }
        }
    }
    @ObservationIgnored private var filesUnderWay: UnsavedText.Registration?
    /// Whether the file chooser for Add Files shows.
    var isChoosingFiles = false
    /// The name or Change Type sheet that shows, which a dismissal the person chooses cancels.
    @ObservationIgnored let shownSheet = ShownSheet()

    init(marfa: MarfaModel, page: PageModel, window: Window) {
        self.marfa = marfa
        self.page = page
        self.window = window
    }

    isolated deinit {
        if let filesUnderWay { services.unsavedText.unregister(filesUnderWay) }
    }

    var backend: any ShellBackend { marfa.backend }
    var services: BrowserServices { marfa.services }

    /// Whether a sheet or a dialog shows, which keeps the keyboard where it is as the palette or Quick Add closes.
    var hasSheetOpen: Bool {
        nameSheet != nil || tagSheet != nil || changeTypeTarget != nil || addingFiles != nil
    }

    // MARK: Tags

    /// Opens the tag picker: in the open item's panel where the open item is what the command changes, else in a sheet
    /// for the selected items.
    func openTagPicker() {
        let ids = window.targets()
        if let open = window.openItemID(), ids == [open] {
            infoPanelShown = true
            panelTagPickerShown = true
        } else if !ids.isEmpty {
            tagSheet = TagSheetTarget(ids: ids)
        }
    }

    /// The most items whose tags are read to mark which tags they carry; for more, no tag is marked.
    static let mostItemsReadForTags = 200

    /// The tag picker for the items of the Add Tag sheet, with the tags each of them carries.
    ///
    /// The tags of up to ``mostItemsReadForTags`` items are read together; for more, none is read or marked.
    func tagPickerModel(for target: TagSheetTarget) async -> TagPickerModel {
        let ids = target.ids
        var carriers: [String: Set<String>] = [:]
        if ids.count <= Self.mostItemsReadForTags, let read = try? await backend.tags(of: ids) {
            for (id, tags) in read {
                for tag in tags { carriers[tag, default: []].insert(id) }
            }
        }
        // A write the person chose can answer after the window has gone, so it holds the backend, not this model.
        let backend = backend
        return TagPickerModel(
            ids: ids, carriers: carriers, use: marfa.catalog.tags, unsaved: services.unsavedText,
            setTag: { [weak self] tag, on in
                await Self.changeTag(on ? .addTag(tag) : .removeTag(tag), on: ids, through: backend) { result, action in
                    self?.window.report(result, action, ids)
                }
            })
    }

    /// Adds or takes off a tag on `ids` through `backend`, and runs `changed` when some items took it.
    ///
    /// A tag name Marfa would refuse is not sent.
    private static func changeTag(
        _ action: ItemAction, on ids: [String], through backend: any ShellBackend,
        changed: @MainActor (BatchResult, ItemAction) -> Void
    ) async -> TagChange {
        var action = action
        if case .addTag(let name) = action {
            let tag = TagName.cleaned(name)
            guard !tag.isEmpty else { return TagChange(kept: [], problem: nil) }
            if let problem = TagName.problem(with: tag) {
                return TagChange(kept: [], problem: Words.tagProblem(problem))
            }
            action = .addTag(tag)
        }
        guard !ids.isEmpty else { return TagChange(kept: [], problem: Words.nothingSelected.string) }
        let result = await backend.apply(action, to: ids)
        let failed = Set(result.failures.map(\.id))
        let kept = ids.filter { !failed.contains($0) }
        let problem = result.failures.first.map {
            Words.failure($0.reason, count: result.failures.count, of: ids.count)
        }
        guard !kept.isEmpty else { return TagChange(kept: [], problem: problem) }
        changed(result, action)
        return TagChange(kept: kept, problem: problem)
    }

    // MARK: The small sheets

    /// How long Add Web Address waits for the page's title before it names the bookmark by its host.
    var titlePatience: Duration = .seconds(2)

    /// The model of a small sheet, with what saving it does.
    func nameSheetModel(for kind: NameSheetKind) -> NameSheetModel {
        NameSheetModel(
            kind, unsaved: services.unsavedText, held: kind == .addWebAddress ? heldBookmarks : nil,
            save: nameSheetSave(for: kind)
        ) { [weak self] in
            self?.nameSheet = nil
        }
    }

    /// Finds a bookmark that holds a typed address, in the copy; a copy that cannot say finds none.
    private var heldBookmarks: HeldBookmarks {
        let backend = backend
        return HeldBookmarks(
            find: { text in
                guard let address = WebAddress(typed: text) else { return nil }
                return try? await backend.bookmark(holding: address)
            },
            open: { [weak self] id in self?.window.open(id) })
    }

    /// What saving a small sheet does: it writes the entry under the idempotency key through the backend, and gives the
    /// reason when it could not.
    ///
    /// A new collection or bookmark takes the key as its item ID.
    ///
    /// A sheet can save after its window and this model have gone, so the write holds the backend and the values it
    /// needs, and only what the window shows afterwards, such as the place it goes to, waits on this model.
    func nameSheetSave(for kind: NameSheetKind) -> @MainActor (NameSheetEntry, String) async -> String? {
        let backend = backend
        let catalog = marfa.catalog
        switch kind {
        case .saveAsView, .newView:
            // A retry under the same key answers the view the first try made, if the first answer was lost.
            let shown = page.shownQuery
            return { [weak self] entry, key in
                guard let query = kind == .newView ? entry.query : shown else {
                    return Words.nothingToSaveAsView.string
                }
                return await Self.attempt {
                    let view = try await backend.saveView(titled: entry.text, as: query, idempotencyKey: key)
                    // The window's tabs and title read the view at once.
                    await catalog.read(.views)
                    self?.window.go(.view(view.id))
                }
            }
        case .newCollection:
            return { [weak self] entry, id in
                await Self.attempt {
                    try await backend.createCollection(titled: entry.text, id: id)
                    self?.window.go(.collection(id))
                }
            }
        case .newCollectionToJoin:
            // The new item joins it on the page it was made from, which stays where it is.
            let newItemPage = newItem
            return { entry, id in
                await Self.attempt {
                    try await backend.createCollection(titled: entry.text, id: id)
                    newItemPage?.join(collection: id, name: entry.text)
                }
            }
        case .renameCollection(let id, _, let version):
            // The rename is made only if nothing renamed the collection since `version`.
            return { entry, _ in
                await Self.attempt { try await backend.renameCollection(id, to: entry.text, at: version) }
            }
        case .addWebAddress:
            // A quit does not wait on the web: the bookmark is named by its host then.
            let unsaved = services.unsavedText
            let patience = titlePatience
            return { [weak self] entry, id in
                guard let address = WebAddress(typed: entry.text) else { return Words.notAWebAddress.string }
                let title =
                    unsaved.quitting
                    ? nil : await Self.first(within: patience) { await backend.pageTitle(of: address.url) }
                return await Self.attempt {
                    try await backend.addWebAddress(address.url, titled: title ?? address.name, id: id)
                    self?.window.openAdded(id)
                }
            }
        }
    }

    /// What `read` answers within `limit`, or `nil` once the limit has passed, whether or not `read` has finished.
    private static func first(
        within limit: Duration, _ read: @escaping @MainActor () async -> String?
    ) async -> String? {
        let reading = Task { await read() }
        guard let answer = await TaskWait.value(of: reading, within: limit) else {
            reading.cancel()
            return nil
        }
        return answer
    }

    /// Runs a write, and gives the reason it failed in words, or `nil` when it worked.
    private static func attempt(_ write: @MainActor () async throws -> Void) async -> String? {
        do {
            try await write()
            return nil
        } catch {
            return Words.reason(error)
        }
    }

    /// Opens Rename Collection with the name and version the copy holds now, which the rename is made against.
    func openRenameCollection() async {
        guard let id = page.collectionID else { return }
        do {
            let basis = try await backend.basis(of: id)
            guard page.collectionID == id else { return }
            nameSheet = .renameCollection(id: id, current: basis.title, version: basis.version)
        } catch {
            window.tellProblem(Words.reason(error))
        }
    }

    // MARK: Change Type

    /// The model of the Change Type sheet for the item, with every type the person may make.
    func changeTypeModel(for target: ChangeTypeTarget) -> ChangeTypeModel {
        let itemID = target.itemID
        return ChangeTypeModel(
            types: marfa.catalog.types.filter(\.creatable), every: marfa.catalog.types, unsaved: services.unsavedText,
            current: { [backend] in try await backend.basis(of: itemID).type },
            read: { [backend] type in try await backend.fieldsNeeded(by: type, for: itemID) },
            // The sheet can change the type after its window has gone, so the write holds the backend.
            save: { [weak self, backend] type, fields in
                await Self.attempt {
                    try await backend.changeType(of: itemID, to: type, supplying: fields)
                    guard let self else { return }
                    self.window.tell(Words.typeChanged(to: self.marfa.catalog.typeNames.label(type)))
                }
            },
            close: { [weak self] in self?.changeTypeTarget = nil })
    }
}
