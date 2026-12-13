import BrowserCore
import Foundation
import Marfa
import Observation

/// Every delete one window makes: to the Bin, for good, an empty of the Bin, a collection and a view, with the question,
/// the progress of a long one and Cancel.
///
/// It runs one delete at a time and judges each by its own result. What it needs of the window it runs in, it reads
/// through ``Window`` at the moment it needs it, so it holds no listing, selection or item of the window's.
@MainActor
@Observable
final class DeleteFlow {
    /// What a delete needs from the window it runs in.
    struct Window {
        /// The window's model, which a delete under way holds until it ends, as a task of the model's own would, so
        /// what the delete saves, says and closes still reaches it after the window has gone.
        var owner: @MainActor () -> AnyObject?
        /// The Bin's listing while the window shows the Bin read from the Marfa, else `nil`.
        var binListing: @MainActor () -> (any ItemListing)?
        /// The item the window shows: an item window's own, or the open item.
        var openItem: @MainActor () -> ItemWatcher?
        var canAskServer: @MainActor () -> Bool
        /// Saves what must be saved before `ids` go to the Bin, and gives why they may not go, having said so, or `nil`.
        ///
        /// Where the window has gone and nothing can be saved, it gives a reason, so nothing goes unsaved.
        var unsavedBeforeBinning: @MainActor (_ ids: [String]) async -> String?
        /// Says what became of an action on items, as the window's other actions do.
        var report: @MainActor (_ result: BatchResult, _ action: ItemAction, _ ids: [String]) -> Void
        /// Takes items deleted for good out of the window, and gives whether the window closed because its item went.
        var purged: @MainActor (_ deleted: [String]) -> Bool
        /// Takes an emptied Bin's items out of the window: the whole selection, and the open item when it went.
        var emptiedBin: @MainActor (_ deleted: [String]) -> Void
        var tell: @MainActor (ShellNotice) -> Void
        /// Reads the views again after the view `id` was deleted, and leaves its page.
        var viewDeleted: @MainActor (_ id: String) async -> Void
        /// Leaves the page of the collection `id`, which has gone to the Bin.
        var collectionGone: @MainActor (_ id: String) -> Void
    }

    /// How far a delete that takes more than one request to the server has got.
    struct DeleteProgress: Equatable, Sendable {
        enum Stage: Equatable, Sendable {
            case reading
            case deleting
            /// The delete waits for the copy to be whole, which can take a while and which Cancel ends.
            case waiting
        }

        var stage: Stage
        /// How many of the items the delete names it has dealt with.
        var done: Int
        var total: Int
    }

    /// A thing the person must confirm before it happens.
    struct Confirmation: Identifiable, Equatable, Sendable {
        enum Kind: Equatable, Sendable {
            case moveToBin
            case purge
            case emptyBin
            case deleteView
            case deleteCollection
        }

        let id = UUID()
        /// When the question was put to the person.
        var askedAt = Date()
        var kind: Kind
        var ids: [String]
        /// What a delete takes to the Bin, or `nil` where the server could not be asked.
        var preview: DeletePreview?
        /// What a delete for good names, at the versions the person is shown.
        var purge: PurgePlan?
        /// Whether the Bin holds more than the list had read when the question was asked, which an empty of the Bin
        /// leaves where it is.
        var binHasMore = false
        /// The name of the view or collection a delete names.
        var name = ""
    }

    /// What reading a delete's preview came to.
    enum DeleteReading: Sendable {
        case read(DeletePreview)
        /// The Marfa cannot be reached, so what goes cannot be shown.
        case unreachable
        /// The read was stopped, or the server refused it and the person is told why.
        case stopped
    }

    @ObservationIgnored private let backend: any ShellBackend
    @ObservationIgnored private let window: Window
    @ObservationIgnored private let unsaved: UnsavedText
    /// What the flow reads the time from, which a test replaces.
    @ObservationIgnored var now: () -> Date

    var confirmation: Confirmation?
    /// The question a long delete holds back until its progress sheet has gone, because a dialog presented while a sheet
    /// is dismissing can be dropped.
    @ObservationIgnored private var heldConfirmation: Confirmation?
    /// Whether the progress sheet is on screen, as the sheet reports it.
    @ObservationIgnored private var progressSheetShown = false
    /// How long a question stands in the way of another delete request.
    ///
    /// After that the flow takes it for one that never reached the screen. A question on screen takes the window's
    /// keys, so a request that comes later was not made while the question was showing; one that comes at once is a key
    /// held down.
    static let questionGrace: TimeInterval = 1
    /// The kind of delete being read or made, so a second request does nothing.
    ///
    /// While it is set, the delete is work a quit waits for (``UnsavedText/registerWork(_:outOfTime:finish:)``), named
    /// by its kind, and a delete that fails stops the quit with why.
    @ObservationIgnored private var deleting: Confirmation.Kind? {
        didSet {
            switch (oldValue, deleting) {
            case (nil, let kind?): deleteStarted(kind)
            case (.some, nil): deleteEnded()
            default: break
            }
        }
    }
    /// Whether a delete is being read or made.
    var isDeleting: Bool { deleting != nil }
    /// The delete's place in ``UnsavedText`` while one is under way.
    @ObservationIgnored private var underWay: UnsavedText.Registration?
    /// What went wrong in the delete under way or last made, as the person is told it.
    @ObservationIgnored private var problem: String?
    /// The quits waiting for the delete under way to end.
    @ObservationIgnored private var waitingForEnd: [CheckedContinuation<Void, Never>] = []
    /// How far a long delete has got, while one shows its progress.
    var deleteProgress: DeleteProgress?
    /// Stops the delete being read or made, for Cancel.
    @ObservationIgnored var stopDelete: (() -> Void)?

    init(backend: any ShellBackend, window: Window, unsaved: UnsavedText, now: @escaping () -> Date = Date.init) {
        self.backend = backend
        self.window = window
        self.unsaved = unsaved
        self.now = now
    }

    // MARK: Waiting for a delete

    private func deleteStarted(_ kind: Confirmation.Kind) {
        problem = nil
        underWay = unsaved.registerWork(Words.deleteWork(kind), outOfTime: Words.deleteOutOfTime(kind)) {
            [weak self] in
            await self?.ended() ?? .nothingToSave
        }
    }

    private func deleteEnded() {
        if let underWay { unsaved.unregister(underWay) }
        underWay = nil
        let waiting = waitingForEnd
        waitingForEnd = []
        for wait in waiting { wait.resume() }
    }

    /// Waits for the delete under way to end, and says whether it went as asked.
    private func ended() async -> FlushOutcome {
        if isDeleting { await withCheckedContinuation { waitingForEnd.append($0) } }
        return problem.map { .failed(reason: $0) } ?? .kept
    }

    /// Says what became of an action on items, and keeps its first failure as the delete's problem.
    private func report(_ result: BatchResult, _ action: ItemAction, _ ids: [String]) {
        if let first = result.failures.first {
            problem = Words.failure(first.reason, count: result.failures.count, of: ids.count)
        }
        window.report(result, action, ids)
    }

    // MARK: Asking

    /// Starts a move to the Bin, wherever the window is: for Move to Bin on an item chosen outside the Bin's list, such
    /// as one found in the palette or open on its page, which is never in the Bin.
    func requestMoveToBin(_ ids: [String]) {
        requestDelete(ids, permanently: false)
    }

    /// Starts a delete for good of items in the Bin: the Bin's list shows them, or the window's open item is one.
    func requestPurge(_ ids: [String]) {
        requestDelete(ids, permanently: true)
    }

    /// Starts a delete for good, which always asks first, or a move to the Bin.
    ///
    /// A request made while another is being read, asked about or made does nothing, so a key held down deletes once.
    func requestDelete(_ ids: [String], permanently: Bool) {
        guard !ids.isEmpty, !isDeleting, !isAsking else { return }
        heldConfirmation = nil
        confirmation = nil
        deleting = permanently ? .purge : .moveToBin
        let owner = window.owner()
        if permanently {
            Task {
                await preparePurge(ids)
                withExtendedLifetime(owner) {}
            }
        } else {
            let task = Task {
                await prepareDelete(ids)
                withExtendedLifetime(owner) {}
            }
            stopDelete = { task.cancel() }
        }
    }

    /// Whether a question is up that this request must not replace: one asked less than ``questionGrace`` ago.
    ///
    /// An older one never reached the screen or was lost on the way, and must not stop every delete after it.
    var isAsking: Bool {
        guard let confirmation else { return false }
        return now().timeIntervalSince(confirmation.askedAt) < Self.questionGrace
    }

    /// Puts `question` to the person, once the progress sheet is gone when one is on screen.
    func ask(_ question: Confirmation) {
        var question = question
        question.askedAt = now()
        if progressSheetShown {
            heldConfirmation = question
            deleteProgress = nil
        } else {
            deleteProgress = nil
            confirmation = question
        }
    }

    /// The progress sheet came on screen.
    func progressSheetAppeared() {
        progressSheetShown = true
    }

    /// The progress sheet has gone: the question it held back goes up now.
    func progressSheetDismissed() {
        progressSheetShown = false
        guard var question = heldConfirmation else { return }
        heldConfirmation = nil
        question.askedAt = now()
        confirmation = question
    }

    /// Stops the delete being read or made, leaving in the Bin what it already moved there.
    func cancelDelete() {
        stopDelete?()
    }

    // MARK: Moving to the Bin

    /// Makes the delete `preview` names as the one Cancel stops, and gives what became of it.
    @discardableResult
    func deleteStoppably(_ preview: DeletePreview) async -> BatchResult {
        let task = Task { await delete(preview) }
        stopDelete = { task.cancel() }
        return await task.value
    }

    /// Reads what a delete takes to the Bin, and asks the person first when it takes more than the items named or
    /// needs more than one request to the server.
    ///
    /// A short delete that takes nothing else goes ahead, because Undo and the Bin bring it back. Where the Marfa cannot
    /// be reached, the person is told that what goes cannot be shown, and asked. Where the server refuses to say for any
    /// other reason, the person is told why, and nothing is deleted.
    func prepareDelete(_ ids: [String]) async {
        deleting = .moveToBin
        defer {
            deleting = nil
            deleteProgress = nil
        }
        let preview: DeletePreview
        switch await readDelete(of: ids) {
        case .read(let read): preview = read
        case .unreachable:
            ask(Confirmation(kind: .moveToBin, ids: ids))
            return
        case .stopped: return
        }
        if preview.othersCount > 0 || preview.plans.count > 1 {
            ask(Confirmation(kind: .moveToBin, ids: ids, preview: preview))
        } else {
            deleteProgress = nil
            await delete(preview)
        }
    }

    /// Asks the server what a delete of `ids` takes to the Bin, every item at every depth.
    func readDelete(of ids: [String]) async -> DeleteReading {
        guard window.canAskServer() else { return .unreachable }
        do {
            let preview = try await backend.deletePreview(of: ids) { showProgress(.reading, done: $0, of: ids.count) }
            try Task.checkCancellation()
            return .read(preview)
        } catch is CancellationError {
            return .stopped
        } catch let error where Self.isUnreachable(error) {
            return .unreachable
        } catch {
            showProblem(Words.couldNotReadDelete(Words.reason(error)))
            return .stopped
        }
    }

    /// Shows how far a delete has got, once it is clear it takes more than one request.
    private func showProgress(_ stage: DeleteProgress.Stage, done: Int, of total: Int) {
        guard done < total || deleteProgress != nil else { return }
        deleteProgress = DeleteProgress(stage: stage, done: done, total: total)
    }

    /// Shows what a delete tells of itself, with the sheet and its Cancel while it waits for the copy.
    private func showDeleteStep(_ step: DeleteStep, of total: Int) {
        let done = deleteProgress?.done ?? 0
        switch step {
        case .dealtWith(let count): showProgress(.deleting, done: count, of: total)
        case .waitingForCopy: deleteProgress = DeleteProgress(stage: .waiting, done: done, total: total)
        case .copyReady: deleteProgress = DeleteProgress(stage: .deleting, done: done, total: total)
        }
    }

    /// Whether a failure means the Marfa could not be reached, rather than that it refused.
    static func isUnreachable(_ error: any Error) -> Bool {
        guard let error = error as? MarfaError else { return false }
        if case .noServer = error { return true }
        return error.isOffline
    }

    /// Moves to the Bin what `preview` names, says what became of it, and gives that.
    @discardableResult
    func delete(_ preview: DeletePreview) async -> BatchResult {
        let owner = window.owner()
        defer { withExtendedLifetime(owner) {} }
        defer { deleteProgress = nil }
        if let unsaved = await window.unsavedBeforeBinning(preview.named) {
            problem = unsaved
            return BatchResult(failures: preview.named.map { BatchResult.Failure(id: $0, reason: unsaved) })
        }
        let result =
            preview.named.isEmpty
            ? BatchResult()
            : await backend.delete(preview) { showDeleteStep($0, of: preview.named.count) }
        let outcome = BatchResult(failures: preview.refused + result.failures)
        report(outcome, .moveToBin, preview.named + preview.refused.map(\.id))
        return outcome
    }

    /// Moves `ids` to the Bin alone, where no preview could be read, once what must be saved first is saved.
    private func moveToBin(_ ids: [String]) async {
        guard !ids.isEmpty else { return }
        if let unsaved = await window.unsavedBeforeBinning(ids) {
            problem = unsaved
            return
        }
        report(await backend.apply(.moveToBin, to: ids), .moveToBin, ids)
    }

    // MARK: Deleting for good

    /// Checks the items at the versions the Bin's list shows them against the server, and asks the person first.
    ///
    /// The delete for good goes at those versions, so an item that changed after it was shown is refused. An item the
    /// list does not show is not in the Bin as far as the person knows, and is refused before the server is asked.
    func preparePurge(_ ids: [String]) async {
        deleting = .purge
        defer { deleting = nil }
        let shown = shownInBin(ids)
        let unshown = ids.filter { id in !shown.contains { $0.id == id } }
        let checked = shown.isEmpty ? PurgePlan(items: []) : await backend.purgePlan(of: shown)
        let plan = PurgePlan(
            items: checked.items,
            refused: checked.refused + unshown.map { .init(id: $0, reason: Words.notShownInBin.string) })
        guard !plan.items.isEmpty else {
            reportPurge(BatchResult(failures: plan.refused), on: plan.refused.map(\.id))
            return
        }
        let only = plan.items.count == 1 ? plan.items.first : nil
        let name = only.flatMap { shownBinnedRow(of: $0.id) }.map(RowText.name)
        ask(Confirmation(kind: .purge, ids: plan.items.map(\.id), purge: plan, name: name ?? ""))
    }

    /// Each of `ids` that the Bin's list shows, or that is the open item and in the Bin, at the version shown, in the
    /// order of `ids`.
    ///
    /// It reads only the rows the list has read, and the open item's row in the copy.
    func shownInBin(_ ids: [String]) -> [PurgePlan.Item] {
        let wanted = Set(ids)
        var shown = Dictionary(
            binShown().filter { wanted.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        if let open = openBinnedItem(), wanted.contains(open.id), shown[open.id] == nil { shown[open.id] = open }
        return ids.compactMap { shown[$0] }
    }

    /// The item the window has open, when its page says it is in the Bin and the copy holds it, at its version.
    private func openBinnedItem() -> PurgePlan.Item? {
        guard let shown = window.openItem(), case .inBin = shown.status, let version = shown.heldVersion
        else { return nil }
        return PurgePlan.Item(id: shown.itemID, version: version)
    }

    /// The row of `id` as the Bin's list shows it, or as the window's open item stands in the Bin.
    private func shownBinnedRow(of id: String) -> ItemRow? {
        if let row = window.binListing()?.readRow(of: id) { return row }
        guard let shown = window.openItem(), shown.itemID == id, case .inBin(let row) = shown.status
        else { return nil }
        return row
    }

    /// Every item the Bin's list shows, each once, at the version it shows, in the list's order.
    ///
    /// An empty of the Bin names exactly these, so an item that reached the Bin after the list was read stays there.
    func binShown() -> [PurgePlan.Item] {
        guard let listing = window.binListing() else { return [] }
        var seen: Set<String> = []
        return (0..<listing.count).compactMap { index in
            guard let id = listing.id(at: index), let version = listing.version(at: index),
                seen.insert(id).inserted
            else { return nil }
            return PurgePlan.Item(id: id, version: version)
        }
    }

    private func reportPurge(_ result: BatchResult, on ids: [String]) {
        let failed = Set(result.failures.map(\.id))
        let deleted = ids.filter { !failed.contains($0) }
        if window.purged(deleted) { return }
        if let first = result.failures.first {
            showProblem(Words.failure(first.reason, count: result.failures.count, of: ids.count))
        } else {
            showNotice(Words.purged(count: ids.count))
        }
    }

    /// Asks about deleting for good every item the Bin's list shows, at the versions it shows.
    ///
    /// Only what the list has read is named, and the question counts it. Where the Bin holds more than the list has
    /// read, the question says those stay.
    func requestEmptyBin() {
        guard !isDeleting, !isAsking else { return }
        let shown = binShown()
        guard !shown.isEmpty else { return }
        heldConfirmation = nil
        ask(
            Confirmation(
                kind: .emptyBin, ids: shown.map(\.id), purge: PurgePlan(items: shown),
                binHasMore: window.binListing()?.hasMore ?? false))
    }

    /// Reads the Bin again after a delete for good, which the copy may not hear of.
    private func refreshBin() async {
        await window.binListing()?.refresh()
    }

    // MARK: Views and collections

    /// Asks before the view `id` is deleted for every app.
    func requestDeleteView(_ id: String, named name: String) {
        guard !isDeleting, !isAsking else { return }
        ask(Confirmation(kind: .deleteView, ids: [id], name: name))
    }

    /// Starts Delete Collection, unless another delete is being read, asked about or made.
    func requestDeleteCollection(_ id: String, named name: String) {
        guard !isDeleting, !isAsking else { return }
        deleting = .deleteCollection
        let owner = window.owner()
        let task = Task {
            await prepareDeleteCollection(id, named: name)
            withExtendedLifetime(owner) {}
        }
        stopDelete = { task.cancel() }
    }

    /// Reads what deleting the collection takes to the Bin, and asks the person with all of it named.
    ///
    /// Where the Marfa cannot be reached, the person is told that what goes cannot be shown, and asked. Where the server
    /// refuses to say for any other reason, the person is told why, and nothing is deleted.
    func prepareDeleteCollection(_ id: String, named name: String) async {
        deleting = .deleteCollection
        defer {
            deleting = nil
            deleteProgress = nil
        }
        switch await readDelete(of: [id]) {
        case .read(let preview) where preview.named.isEmpty:
            await delete(preview)
        case .read(let preview):
            ask(Confirmation(kind: .deleteCollection, ids: [id], preview: preview, name: name))
        case .unreachable:
            ask(Confirmation(kind: .deleteCollection, ids: [id], name: name))
        case .stopped:
            break
        }
    }

    private func deleteView(_ id: String) async {
        do {
            try await backend.deleteView(id)
            await window.viewDeleted(id)
            showNotice(Words.viewDeleted.string)
        } catch {
            showProblem(Words.couldNotDeleteView(Words.reason(error)))
        }
    }

    /// Moves the collection to the Bin with what the person was shown would go with it, and leaves its page once all
    /// of it has gone.
    ///
    /// The server refuses the delete when more or less would go than the preview read. Where the Marfa could not be
    /// reached to read one, the collection alone is queued and the server takes the rest when it arrives. When any of
    /// it stays, the page stays, with why.
    func deleteCollection(_ id: String, as preview: DeletePreview?) async {
        let result: BatchResult
        if let preview {
            result = await deleteStoppably(preview)
        } else {
            result = await backend.apply(.moveToBin, to: [id])
            report(result, .moveToBin, [id])
        }
        if result.failures.isEmpty { window.collectionGone(id) }
    }

    // MARK: Answering

    func confirm(_ confirmation: Confirmation) async {
        let owner = window.owner()
        defer { withExtendedLifetime(owner) {} }
        self.confirmation = nil
        guard !isDeleting else { return }
        deleting = confirmation.kind
        defer { deleting = nil }
        switch confirmation.kind {
        case .moveToBin:
            if let preview = confirmation.preview {
                await deleteStoppably(preview)
            } else {
                await moveToBin(confirmation.ids)
            }
        case .purge:
            guard let plan = confirmation.purge else { return }
            let result = await backend.purge(plan)
            reportPurge(
                BatchResult(failures: plan.refused + result.failures),
                on: plan.items.map(\.id) + plan.refused.map(\.id))
            await refreshBin()
        case .deleteView:
            guard let id = confirmation.ids.first else { return }
            await deleteView(id)
        case .deleteCollection:
            guard let id = confirmation.ids.first else { return }
            await deleteCollection(id, as: confirmation.preview)
        case .emptyBin:
            guard let plan = confirmation.purge else { return }
            let result = await backend.purge(plan)
            let failed = Set(result.failures.map(\.id))
            window.emptiedBin(plan.items.map(\.id).filter { !failed.contains($0) })
            await refreshBin()
            let bin = window.binListing()
            if let first = result.failures.first {
                showProblem(Words.failure(first.reason, count: result.failures.count, of: plan.items.count))
            } else if bin?.count == 0, bin?.hasMore == false {
                showNotice(Words.binEmptied.string)
            } else {
                showNotice(Words.purged(count: plan.items.count))
            }
        }
    }

    // MARK: Telling

    private func showNotice(_ text: String) {
        window.tell(ShellNotice(text: text, kind: .info))
    }

    private func showProblem(_ text: String) {
        problem = text
        window.tell(ShellNotice(text: text, kind: .problem))
    }
}

extension ItemListing {
    /// The row the listing holds for `id`, or `nil` where it lists no such item or has not read its row.
    func readRow(of id: String) -> ItemRow? {
        guard let index = (0..<count).first(where: { self.id(at: $0) == id }) else { return nil }
        return row(at: index)
    }
}
