import BrowserCore
import Foundation
import Observation

/// One of the two texts the editor holds for an item.
public enum EditorPart: String, Hashable, Sendable, CaseIterable {
    case title
    case body

    /// The name the part's text field registers with `UnsavedText`, in words the person reads when it cannot save.
    var fieldName: String {
        switch self {
        case .title: String(localized: "Title", bundle: .module)
        case .body: String(localized: "Text", bundle: .module)
        }
    }
}

/// Whether the item the editor shows is still there to edit.
public enum ItemPresence: Hashable, Sendable {
    case here
    case notHereYet
    case gone
}

/// What the page holds that the app has not yet been told.
public enum PageHandOver: Hashable, Sendable {
    /// The page holds nothing the session does not.
    case nothing
    /// The page's latest text, which the session did not have.
    case text(String)
    /// The page could not hand its text over.
    case failed(String)
}

/// The page that shows the body, as the session sees it.
@MainActor
public protocol EditorPageDriving: AnyObject {
    /// Shows `markdown` in place of what the page holds.
    func show(_ markdown: String)
    /// Asks the page for text it has not reported.
    func handOver() async -> PageHandOver
}

/// Whether two texts are the same bytes.
///
/// Swift's `==` counts "é" typed as one character and as two as equal, and a text that differs only so is still a
/// different text to save.
func same(_ first: String?, _ second: String?) -> Bool {
    switch (first, second) {
    case (nil, nil): true
    case (let first?, let second?): first.utf8.elementsEqual(second.utf8)
    default: false
    }
}

/// The text of one open item and what became of every save of it.
///
/// The session holds the title and the body as the person typed them, and the text the Marfa is known to hold, the text
/// waiting in the queue and the text a save did not keep. It saves only the part that changed, based on the version
/// that part was read at, and never lets an answer, a remote change or a closing window replace text it has not saved.
@MainActor
@Observable
public final class EditorSession {
    /// Where the session is in opening the item.
    public enum Phase: Hashable, Sendable {
        case opening
        case ready
        /// The copy does not hold the item yet.
        case notHereYet
        /// The item was deleted, or is no longer held.
        case gone
        /// The item could not be read, with the reason.
        case unavailable(String)
    }

    /// Something the person is told about, until it is settled or dismissed.
    public struct Notice: Identifiable, Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// A save was held back: it stays, and goes again on the next change or Try Again.
            case held
            case refused
            case couldNotKeep
            /// The Marfa kept its own text and wrote the person's to this item.
            case keptAsCopy(String)
            case changedElsewhere
            case deleted
            case pageTrouble
        }

        public let id: UUID
        public var kind: Kind
        public var message: String
        /// The part the notice is about, when it is about one.
        public var part: EditorPart?
        /// The text a save did not keep, for the person to copy.
        public var unsent: DocumentEdit?

        /// Whether Try Again does anything for this notice.
        public var canTryAgain: Bool {
            switch kind {
            case .held, .refused, .couldNotKeep: true
            default: false
            }
        }
    }

    public let itemID: String
    public private(set) var phase = Phase.opening
    public private(set) var notices: [Notice] = []
    /// Whether the item was read, so its text can be edited.
    public var canEdit: Bool { opened }
    /// Whether a connector keeps the item read only.
    ///
    /// This is advice: editing is allowed.
    public private(set) var readOnly = false
    /// The title, as the person has it in the field.
    public var title = "" {
        didSet { if !same(title, oldValue) { textChanged() } }
    }
    /// The body, as the page last reported it.
    public private(set) var body = ""

    private struct State {
        /// What the Marfa is known to hold, and the version it was read at.
        var held = ""
        var version: Int64 = 0
        /// Text in a save that has not returned yet.
        var sending: String?
        /// Text sent and kept in the queue, until the Marfa answers.
        var queued: String?
        /// Text a save did not keep, until it is saved.
        var failed: String?
        /// Whether a flush has already said that `failed` was not kept.
        var told = false
    }

    private var states: [EditorPart: State] = [.title: State(), .body: State()]
    private var opened = false
    private var page: (any EditorPageDriving)?
    private var registrations: [UnsavedText.Registration] = []
    private var watchers: [Task<Void, Never>] = []
    private var debounce: Task<Void, Never>?
    private var tail: Task<Void, Never>?
    private var heldBack: ItemText?

    private let document: any ItemDocument
    private let presence: AsyncStream<ItemPresence>?
    private let unsavedText: UnsavedText?
    private let rescue: TextRescue
    private let saveDelay: Duration
    private let settlementWait: Duration

    /// - Parameters:
    ///   - saveDelay: How long typing pauses before the text is saved.
    ///   - settlementWait: How long a flush waits for the Marfa to answer an earlier save of the same text before it
    ///     sends the newer text anyway.
    public init(
        document: any ItemDocument, unsavedText: UnsavedText? = nil, rescue: TextRescue = .standard(),
        presence: AsyncStream<ItemPresence>? = nil, saveDelay: Duration = .seconds(1),
        settlementWait: Duration = .seconds(3)
    ) {
        self.document = document
        self.itemID = document.id
        self.unsavedText = unsavedText
        self.rescue = rescue
        self.presence = presence
        self.saveDelay = saveDelay
        self.settlementWait = settlementWait
    }

    // MARK: Lifecycle

    /// Registers the title and the body with `UnsavedText`, follows the item and reads it.
    public func start() async {
        guard watchers.isEmpty else { return }
        register()
        let updates = document.updates()
        let settlements = document.settlements()
        watchers.append(
            Task { [weak self] in
                for await item in updates {
                    guard let self else { return }
                    await self.received(item)
                }
            })
        watchers.append(
            Task { [weak self] in
                for await settlement in settlements {
                    guard let self else { return }
                    await self.settled(settlement)
                }
            })
        if let presence {
            watchers.append(
                Task { [weak self] in
                    for await state in presence {
                        guard let self else { return }
                        await self.presenceChanged(state)
                    }
                })
        }
        await read()
    }

    /// Saves what is unsaved, then unregisters and stops following the item.
    ///
    /// Showing another item, closing the window and signing out call this or ``flush(_:)`` first.
    public func stop() async {
        _ = await flush(.title)
        _ = await flush(.body)
        debounce?.cancel()
        for watcher in watchers { watcher.cancel() }
        watchers = []
        unregister()
    }

    private func register() {
        guard let unsavedText, registrations.isEmpty else { return }
        for part in EditorPart.allCases {
            registrations.append(
                unsavedText.register(part.fieldName) { [weak self] in
                    guard let self else { return .nothingToSave }
                    return await self.flush(part)
                })
        }
    }

    private func unregister() {
        for registration in registrations { unsavedText?.unregister(registration) }
        registrations = []
    }

    /// Connects the page that shows the body, and shows it the text now.
    public func attach(_ page: any EditorPageDriving) {
        self.page = page
        if opened { page.show(body) }
    }

    public func detach(_ page: any EditorPageDriving) {
        if self.page === page { self.page = nil }
    }

    // MARK: Reading

    private func read() async {
        do {
            guard let text = try await document.read() else {
                if phase != .ready { phase = .gone }
                return
            }
            open(text)
        } catch {
            phase = .unavailable(Self.words(for: error))
        }
    }

    private func open(_ text: ItemText) {
        opened = true
        readOnly = text.readOnly
        for part in EditorPart.allCases {
            states[part] = State(held: Self.value(of: part, in: text), version: text.version)
        }
        setTitleFromMarfa(Self.value(of: .title, in: text))
        setBodyFromMarfa(Self.value(of: .body, in: text))
        phase = .ready
    }

    private func setTitleFromMarfa(_ value: String) {
        title = value
    }

    private func setBodyFromMarfa(_ value: String) {
        body = value
        page?.show(value)
    }

    private static func value(of part: EditorPart, in text: ItemText) -> String {
        switch part {
        case .title: text.title ?? ""
        case .body: text.body ?? ""
        }
    }

    private func draft(_ part: EditorPart) -> String {
        part == .title ? title : body
    }

    private func isUnsaved(_ part: EditorPart) -> Bool {
        let state = states[part, default: State()]
        return !same(draft(part), state.queued ?? state.held)
    }

    // MARK: Typing

    /// The page reports the body.
    ///
    /// A report of a replaced load is text the person typed before the page took other text, so it is kept and shown
    /// again.
    public func bodyEdited(_ markdown: String, replaced: Bool = false) {
        guard opened else { return }
        body = markdown
        if replaced { page?.show(markdown) }
        textChanged()
    }

    private func textChanged() {
        guard opened, EditorPart.allCases.contains(where: isUnsaved) else { return }
        debounce?.cancel()
        debounce = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled, let self else { return }
            await self.save(force: false)
        }
    }

    // MARK: Flushing

    /// Saves `part` now, and says what became of its text.
    ///
    /// The text counts as kept once the Marfa has it or has it queued, or, after a save did not keep it and the person
    /// was told, once it is in the file ``TextRescue`` wrote. A later flush of text that was not kept says so first.
    public func flush(_ part: EditorPart) async -> FlushOutcome {
        guard opened else { return .nothingToSave }
        if part == .body, let page {
            switch await page.handOver() {
            case .nothing: break
            case .text(let text): if !same(text, body) { bodyEdited(text) }
            case .failed(let reason):
                let place = keepApart(.body, text: body)
                return .failed(reason: reason + place)
            }
        }
        debounce?.cancel()
        let before = states[part, default: State()]
        guard isUnsaved(part) || before.queued != nil || before.sending != nil || before.failed != nil else {
            return .nothingToSave
        }
        for _ in 0..<3 where isUnsaved(part) { await save(force: true) }
        var state = states[part, default: State()]
        if let failed = state.failed, same(failed, draft(part)) {
            guard state.told else {
                state.told = true
                states[part] = state
                return .failed(reason: reasonText(for: part))
            }
            return rescue.kept(itemID: itemID, part: part.rawValue) == nil
                ? .failed(reason: reasonText(for: part)) : .kept
        }
        if isUnsaved(part) {
            return .failed(reason: String(localized: "The text didn’t finish saving.", bundle: .module))
        }
        return .kept
    }

    private func reasonText(for part: EditorPart) -> String {
        let note = notices.last { $0.part == part && $0.canTryAgain }
        let why = note?.message ?? String(localized: "The text wasn’t saved.", bundle: .module)
        return why
    }

    /// Keeps text in a file, and says where, as a sentence to add to a reason.
    private func keepApart(_ part: EditorPart, text: String) -> String {
        guard let url = rescue.keep(text, itemID: itemID, part: part.rawValue) else { return "" }
        return " " + String(localized: "A copy of your text is in \(url.path).", bundle: .module)
    }

    // MARK: Saving

    /// Saves the parts that changed.
    ///
    /// - Parameter force: Sends text even where an earlier save of the same part has no answer yet. Without it, text
    ///   waits for that answer, so one save never lands on another of the same session as if it were another writer's.
    public func save(force: Bool) async {
        await save(force: force, retrying: false)
    }

    /// Sends the text a save did not keep once more.
    public func tryAgain() async {
        await save(force: true, retrying: true)
    }

    private func save(force: Bool, retrying: Bool) async {
        let previous = tail
        let pass = Task { [weak self] in
            await previous?.value
            await self?.pass(force: force, retrying: retrying)
        }
        tail = pass
        await pass.value
    }

    private func pass(force: Bool, retrying: Bool) async {
        guard opened else { return }
        if force {
            for part in EditorPart.allCases where isUnsaved(part) { await settlementOrWait(part) }
        }
        var edit = DocumentEdit()
        var base = Int64.max
        for part in EditorPart.allCases {
            let state = states[part, default: State()]
            let text = draft(part)
            guard !same(text, state.queued ?? state.held) else { continue }
            if state.queued != nil, !force { continue }
            if same(state.failed, text), !retrying { continue }
            switch part {
            case .title: edit.title = text
            case .body: edit.body = text
            }
            base = min(base, state.version)
        }
        guard !edit.isEmpty else { return }
        for (part, text) in parts(of: edit) { states[part, default: State()].sending = text }
        do {
            let outcome = try await document.save(edit, readAt: base)
            await handle(outcome, for: edit)
        } catch {
            keepUnsent(edit, kind: .couldNotKeep, reason: Self.couldNotKeep(error))
        }
        for (part, _) in parts(of: edit) { states[part, default: State()].sending = nil }
        removeNotices { $0.kind == .changedElsewhere && !isUnsaved($0.part ?? .body) }
    }

    /// Waits for the answer to an earlier save of `part`, for a while.
    private func settlementOrWait(_ part: EditorPart) async {
        guard states[part]?.queued != nil else { return }
        let clock = ContinuousClock()
        let deadline = clock.now + settlementWait
        while states[part]?.queued != nil, clock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    private func settled(_ settlement: SaveSettlement) async {
        await handle(settlement.outcome, for: settlement.edit)
        if let held = heldBack, !hasQueued {
            heldBack = nil
            await received(held)
        }
        if EditorPart.allCases.contains(where: { isUnsaved($0) }) { textChanged() }
    }

    private var hasQueued: Bool {
        states.values.contains { $0.queued != nil }
    }

    private func parts(of edit: DocumentEdit) -> [(part: EditorPart, text: String)] {
        var result: [(EditorPart, String)] = []
        if let title = edit.title { result.append((.title, title)) }
        if let body = edit.body { result.append((.body, body)) }
        return result
    }

    private func handle(_ outcome: SaveOutcome, for edit: DocumentEdit) async {
        switch outcome {
        case .saved(let version), .merged(let version, _):
            for (part, text) in parts(of: edit) { accepted(part, text, version: version) }
        case .queued:
            for (part, text) in parts(of: edit) {
                states[part, default: State()].queued = text
            }
        case .keptAsCopy(let copyID, _):
            for (part, text) in parts(of: edit) { await keptAsCopy(part, text) }
            let words = String(
                localized: "The Marfa kept its own text for this item, and saved yours as a copy.", bundle: .module)
            replaceNotices(
                of: nil, with: Notice(id: UUID(), kind: .keptAsCopy(copyID), message: words, part: nil, unsent: nil))
        case .held(let unsent):
            keepUnsent(unsent.edit.isEmpty ? edit : unsent.edit, kind: .held, reason: unsent.reason)
        case .refused(let unsent):
            keepUnsent(unsent.edit.isEmpty ? edit : unsent.edit, kind: .refused, reason: unsent.reason)
        }
    }

    private func accepted(_ part: EditorPart, _ text: String, version: Int64) {
        var state = states[part, default: State()]
        state.held = text
        if version > state.version { state.version = version }
        if same(state.queued, text) { state.queued = nil }
        if same(state.failed, text) {
            state.failed = nil
            state.told = false
        }
        states[part] = state
        if same(draft(part), text) { rescue.release(itemID: itemID, part: part.rawValue) }
        removeNotices { $0.part == part && $0.canTryAgain && !isUnsaved(part) }
    }

    /// The Marfa kept its own text, so the person's is in a copy.
    ///
    /// Where nothing was typed since, the editor shows what the item holds now.
    private func keptAsCopy(_ part: EditorPart, _ text: String) async {
        var state = states[part, default: State()]
        if same(state.queued, text) { state.queued = nil }
        if same(state.failed, text) {
            state.failed = nil
            state.told = false
        }
        states[part] = state
        rescue.release(itemID: itemID, part: part.rawValue)
        guard same(draft(part), text), let current = try? await document.read() else { return }
        var after = states[part, default: State()]
        after.held = Self.value(of: part, in: current)
        after.version = current.version
        states[part] = after
        switch part {
        case .title: setTitleFromMarfa(after.held)
        case .body: setBodyFromMarfa(after.held)
        }
    }

    /// Text that was not kept: it stays in the editor and in a file, and the person is told why.
    private func keepUnsent(_ edit: DocumentEdit, kind: Notice.Kind, reason: String) {
        for (part, text) in parts(of: edit) {
            var state = states[part, default: State()]
            if same(state.queued, text) { state.queued = nil }
            state.failed = text
            state.told = false
            states[part] = state
            let place = rescue.keep(text, itemID: itemID, part: part.rawValue)
            let words =
                place.map { reason + " " + String(localized: "A copy of your text is in \($0.path).", bundle: .module) }
                ?? reason
            replaceNotices(
                of: part,
                with: Notice(
                    id: UUID(), kind: kind, message: words, part: part,
                    unsent: DocumentEdit(title: part == .title ? text : nil, body: part == .body ? text : nil)))
        }
    }

    private static func couldNotKeep(_ error: any Error) -> String {
        String(localized: "The text couldn’t be kept: \(words(for: error)) Your text stays here.", bundle: .module)
    }

    static func words(for error: any Error) -> String {
        let text = error.localizedDescription
        return text.hasSuffix(".") ? text : text + "."
    }

    // MARK: Changes elsewhere

    private func received(_ text: ItemText) async {
        guard opened else {
            open(text)
            return
        }
        readOnly = text.readOnly
        // The Marfa shows a save of this editor at once, and may take it back: nothing is replaced until it answers.
        guard !hasQueued else {
            heldBack = text
            return
        }
        for part in EditorPart.allCases {
            let incoming = Self.value(of: part, in: text)
            var state = states[part, default: State()]
            if same(incoming, state.held) || same(incoming, state.sending) { continue }
            if same(incoming, draft(part)) {
                state.held = incoming
                state.version = text.version
                state.failed = nil
                states[part] = state
                rescue.release(itemID: itemID, part: part.rawValue)
                continue
            }
            if isUnsaved(part) || state.failed != nil {
                let words = String(
                    localized:
                        "This item changed on your Marfa while you were editing. Your text is kept, and your changes merge when they save.",
                    bundle: .module)
                replaceNotices(
                    of: part,
                    with: Notice(id: UUID(), kind: .changedElsewhere, message: words, part: part, unsent: nil),
                    onlyKind: .changedElsewhere)
                continue
            }
            state.held = incoming
            state.version = text.version
            states[part] = state
            switch part {
            case .title: setTitleFromMarfa(incoming)
            case .body: setBodyFromMarfa(incoming)
            }
        }
    }

    private func presenceChanged(_ state: ItemPresence) async {
        switch state {
        case .here:
            if !opened {
                await read()
            } else if phase == .gone {
                phase = .ready
                removeNotices { $0.kind == .deleted }
            }
        case .notHereYet:
            if !opened { phase = .notHereYet }
        case .gone:
            phase = .gone
            let words = String(
                localized:
                    "This item was deleted. Anything you type here can’t be saved, but it stays here until you close it.",
                bundle: .module)
            replaceNotices(
                of: nil, with: Notice(id: UUID(), kind: .deleted, message: words, part: nil, unsent: nil),
                onlyKind: .deleted)
        }
    }

    // MARK: Notices

    /// Tells the person something went wrong with the page itself.
    public func pageTrouble(_ message: String) {
        replaceNotices(
            of: nil, with: Notice(id: UUID(), kind: .pageTrouble, message: message, part: nil, unsent: nil),
            onlyKind: .pageTrouble)
    }

    /// Keeps text the page refused in a file, and tells the person.
    public func keepRefusedText(_ text: String) {
        guard !text.isEmpty else { return }
        let place = rescue.keep(text, itemID: itemID, part: "refused")
        var words = String(
            localized:
                "Some of what you typed reached a folded section, so the editor opened it and didn’t take the text.",
            bundle: .module)
        if let place { words += " " + String(localized: "A copy of your text is in \(place.path).", bundle: .module) }
        replaceNotices(
            of: nil,
            with: Notice(id: UUID(), kind: .pageTrouble, message: words, part: nil, unsent: DocumentEdit(body: text)),
            onlyKind: .pageTrouble)
    }

    public func dismiss(_ notice: Notice) {
        removeNotices { $0.id == notice.id }
    }

    /// The text of a notice for the person to copy, with the title first.
    public func unsentText(of notice: Notice) -> String? {
        guard let unsent = notice.unsent else { return nil }
        return [unsent.title, unsent.body].compactMap { $0 }.joined(separator: "\n\n")
    }

    private func replaceNotices(of part: EditorPart?, with notice: Notice, onlyKind: Notice.Kind? = nil) {
        removeNotices { existing in
            if let onlyKind { return existing.kind == onlyKind && existing.part == part }
            return existing.part == part && existing.canTryAgain == notice.canTryAgain && part != nil
        }
        notices.append(notice)
    }

    private func removeNotices(where matches: (Notice) -> Bool) {
        notices.removeAll(where: matches)
    }
}
