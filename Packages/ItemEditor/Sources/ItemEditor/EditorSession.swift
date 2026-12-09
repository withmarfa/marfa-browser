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

/// A piece of text the Marfa does not hold.
public struct UnkeptText: Hashable, Sendable {
    /// Where the text came from: a part of the item, or text that never went to the item, kept in a file.
    public enum Source: Hashable, Sendable {
        case part(EditorPart)
        case filed(UUID)
    }

    public let source: Source
    /// The field the text belongs to, in words the person reads.
    public let field: String
    public let text: String
    /// Why the Marfa does not hold the text, without saying where the text is.
    public let reason: String
    /// The file that holds the text byte for byte as it is now, when one does.
    public let file: URL?
}

/// What the page holds of one field that the app has not yet been told.
///
/// The body's text is a `HandedOverText`, which carries the number of the showing it was typed into. The title has no
/// showings, so its text is a `String`.
public enum PageHandOver<Text: Hashable & Sendable>: Hashable, Sendable {
    /// The page holds nothing the session does not.
    case nothing
    /// The page's latest text, which the session did not have.
    case text(Text)
    /// The page could not hand its text over.
    case failed(String)
}

/// What became of a title the session asked the page to show in place of the one it holds.
public enum TitleShown: Hashable, Sendable {
    /// The field shows the session's title.
    case shown
    /// The person changed the field since the session last heard, so their typing stays. The session has been told
    /// of it by the time it gets this answer.
    case typed
    /// An input method is composing in the field, so it stays as it is until that ends.
    case composing
    /// The page gave no answer, as when its process ended under the call. The field shows what it showed, or the
    /// title the session last set once the page loads again, so the session offers the title again.
    case unanswered
}

/// The page that shows the body and the title's field, as the session sees it.
///
/// The session holds the title and saves it. A page that draws no title, such as a test's, takes the defaults: every
/// title is shown, and there is none to hand over.
@MainActor
public protocol EditorPageDriving: AnyObject {
    /// Shows `markdown` in place of what the page holds, and gives the number of this showing.
    ///
    /// Each report of the page's text carries the number of the showing it was typed into.
    @discardableResult func show(_ markdown: String) -> Int
    /// Asks the page for text it has not reported, with the number of the showing it was typed into.
    func handOver() async -> PageHandOver<HandedOverText>
    /// Shows `title` in the title's field, in place of whatever it holds.
    func setTitle(_ title: String)
    /// Shows `title` in the title's field only while the field still holds `expected`, the title the session has, or
    /// holds nothing the person typed since the page last showed a title.
    ///
    /// A change the person just made may still be on its way to the session, and it must never be replaced.
    func offerTitle(_ title: String, replacing expected: String) async -> TitleShown
    /// Asks the page for a title the person changed that the session may not have yet.
    func handOverTitle() async -> PageHandOver<String>
}

extension EditorPageDriving {
    public func setTitle(_ title: String) {}
    public func offerTitle(_ title: String, replacing expected: String) async -> TitleShown { .shown }
    public func handOverTitle() async -> PageHandOver<String> { .nothing }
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
/// Text it cannot save goes to a new file of its own (``TextRescue``), and the person is told where.
///
/// Every check of text the Marfa does not hold reads one list (``unkeptText``): the close dialog, the flush of a quit or
/// a sign-out, and the report after a close. The person acknowledges a piece only by answering something that named it
/// and its file: Quit Anyway, or Dismiss on its notice. Close in the dialog names no file, so it acknowledges nothing.
/// Text that changes after that needs a new answer, and text in no file is never acknowledged.
///
/// Every change to what the session knows of its saves runs as one job on one serial queue, in the order it came: a
/// saving pass, a settlement, an update, a change in where the item stands, a title offered again, a flush, showing
/// the item's text and stopping. A job that waits on the page or the document holds the queue until it ends, so no
/// other job runs in the middle of it. Typing is not a job: the page's reports change the text the session holds at
/// once, between any two steps of a job, and every job reads the text again after each wait. So does a flush's
/// question to the page, which comes before its job. A job never waits for another job, which would wait for it in
/// turn: it calls the other's work directly. No job waits for a settlement either: a save the Marfa has not answered
/// ends as queued, and its settlement is a job of its own.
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

    /// A state change that runs on the session's queue.
    enum Job: Hashable, Sendable {
        /// A saving pass, from a pause in typing, Save, Try Again or text the page reported late.
        case pass
        case settlement
        case update
        case presence
        /// A title changed elsewhere, offered to the page again.
        case titleRetry
        case flush
        case showItemText
        case stop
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
            /// The page did not take text typed into a folded section. Each such text has a notice of its own.
            case foldedText
            /// Text that cannot go to the item is in a file.
            case keptInFile
        }

        public let id: UUID
        public var kind: Kind
        public var message: String
        /// The part the notice is about, when it is about one.
        public var part: EditorPart?
        /// The text a save did not keep, for the person to copy.
        public var unsent: DocumentEdit?
        /// The file that holds the text, for the person to find.
        public var file: URL?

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
    /// Whether text typed since a save became a copy is kept in a file instead of going to the item.
    public var holdsTextOfACopy: Bool { states.values.contains { $0.copy != nil } }
    /// The title, as the person has it in the field.
    public var title = "" {
        didSet {
            guard !same(title, oldValue) else { return }
            renameFields()
            textChanged()
        }
    }
    /// The body, as the page last reported it.
    public private(set) var body = ""

    /// A file this session wrote, and the text it wrote there.
    private struct Rescued {
        var url: URL
        var text: String
    }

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
        /// Why `failed` was not kept, without saying where it is.
        var reason: String?
        /// The latest file this session wrote the part's text to.
        var file: Rescued?
        /// The copy the part's text went to, while what is typed since is kept in a file instead of sent.
        var copy: String?
    }

    /// What the page showed in one showing: the body and the version it was based on.
    private struct Showing {
        var text: String
        var version: Int64
    }

    /// Text the page reported from a showing it had already replaced, to save on that showing's version.
    private struct LateText {
        var text: String
        var version: Int64
    }

    /// How many recent showings the session remembers, for reports that arrive after newer text was shown.
    private static let showingsKept = 8

    private var states: [EditorPart: State] = [.title: State(), .body: State()]
    private var opened = false
    private var page: (any EditorPageDriving)?
    private var registrations: [EditorPart: UnsavedText.Registration] = [:]
    private var lingering: [EditorPart: UnsavedText.Registration] = [:]
    private var watchers: [Task<Void, Never>] = []
    private var debounce: Task<Void, Never>?
    /// The job that runs now, and the jobs waiting their turn behind it, in order.
    @ObservationIgnored private(set) var running: Job?
    /// The task that runs `running`, so a job that waits for another job stops at once in a test instead of hanging.
    @ObservationIgnored private var jobTask: Int?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var turns: [(job: Job, turn: CheckedContinuation<Void, Never>)] = []
    var waiting: [Job] { turns.map(\.job) }
    /// The wait before a title changed elsewhere is offered to the page again, after the page gave no answer or while
    /// an input method composes there.
    private var titleRetry: Task<Void, Never>?
    private static let titleRetryDelay: Duration = .milliseconds(500)
    private var heldBack: ItemText?
    /// The newest version of the item the session has heard of.
    private var latest: ItemText?
    private var showings: [Int: Showing] = [:]
    private var showing = 0
    private var late: [LateText] = []
    private var lateQueued: [String] = []
    /// Text that never went to the item, kept in a file the session never removes, with its notice's identifier.
    private struct Filed {
        let id: UUID
        let text: String
        let reason: String
        /// `nil` while writing the file fails.
        var file: URL?
    }

    /// A piece of unkept text as the person saw it: its text and the file that held it.
    private struct Seen: Equatable {
        var text: String
        var file: URL
    }

    private var filed: [Filed] = []
    /// The pieces the person acknowledged, as they were then.
    private var acknowledged: [UnkeptText.Source: Seen] = [:]
    /// The pieces a flush whose report the person sees named with their file, as they were then.
    ///
    /// A stopped session tells of each such piece once; a session whose editor shows tells of it until it is
    /// acknowledged, and Quit Anyway acknowledges what the quit's flush named.
    private var reported: [UnkeptText.Source: Seen] = [:]
    /// What the latest flush of a part named, until `UnsavedText` says its answer reached the report the person sees.
    private struct Telling {
        var pieces: [UnkeptText.Source: Seen] = [:]
        var untold: String?
    }

    private var telling: [EditorPart: Telling] = [:]
    /// Why a flush no one reported could not keep a part's text, for the next flush the person sees.
    private var untold: [EditorPart: String] = [:]
    /// Whether the session has stopped, so its parts are no longer registered while its editor shows.
    private var stopped = false

    /// How many times leaving an item saves again for text typed while it saved.
    private static let leavingPasses = 8

    private let document: any ItemDocument
    private let unsavedText: UnsavedText?
    private let rescue: TextRescue
    private let saveDelay: Duration

    /// - Parameter saveDelay: How long typing pauses before the text is saved.
    public init(
        document: any ItemDocument, unsavedText: UnsavedText? = nil, rescue: TextRescue = .standard(),
        saveDelay: Duration = .seconds(1)
    ) {
        self.document = document
        self.itemID = document.id
        self.unsavedText = unsavedText
        self.rescue = rescue
        self.saveDelay = saveDelay
    }

    // MARK: Lifecycle

    /// Registers the title and the body with `UnsavedText`, follows the item and reads it.
    ///
    /// A document that reports where its item stands (`DocumentPresenceReporting`) tells the session when the item has
    /// not reached this Mac yet and when it is deleted.
    public func start() async {
        guard watchers.isEmpty else { return }
        register()
        let updates = document.updates()
        let settlements = document.settlements()
        watchers.append(
            Task { [weak self] in
                for await item in updates {
                    guard let self else { return }
                    await self.serially(.update) { await self.received(item) }
                }
            })
        watchers.append(
            Task { [weak self] in
                for await settlement in settlements {
                    guard let self else { return }
                    await self.serially(.settlement) { await self.settled(settlement) }
                }
            })
        if let presence = (document as? any DocumentPresenceReporting)?.presence() {
            watchers.append(
                Task { [weak self] in
                    for await state in presence {
                        guard let self else { return }
                        await self.serially(.presence) { await self.presenceChanged(state) }
                    }
                })
        }
        await read()
    }

    /// Saves what is unsaved, then unregisters and stops following the item.
    ///
    /// It saves again while text typed during a save is unsent, so the caller locks the editor first. Text that could
    /// not be saved goes to a file. A part with unkept text the person has neither acknowledged nor been told of stays
    /// registered with `UnsavedText`, holding the session, until a flush whose report the person sees names it, so a
    /// quit still asks about it. Showing another item, closing the window and signing out call this. It runs after
    /// every job before it on the queue, and a second call finds the session stopped.
    public func stop() async {
        await serially(.stop) { await self.stopping() }
    }

    private func stopping() async {
        guard !stopped else { return }
        for _ in 0..<Self.leavingPasses {
            for part in EditorPart.allCases { _ = await flush(part, shown: false) }
            // A page that could not hand its text over once is not asked again: each ask waits for it.
            guard untold.isEmpty, EditorPart.allCases.contains(where: hasUnsentText) else { break }
        }
        debounce?.cancel()
        titleRetry?.cancel()
        for watcher in watchers { watcher.cancel() }
        watchers = []
        unregister()
        stopped = true
        // A report seen while the editor showed, followed by Don't Quit, acknowledged nothing: the report after the
        // close names each file again. An answer still on its way from before the close tells nothing either.
        reported = [:]
        telling = [:]
        fileUnfiled()
        for part in EditorPart.allCases {
            if isUnsaved(part) { _ = secured(part) }
            if needsTelling(part) { linger(part) }
        }
    }

    /// Whether the person has yet to hear of some unkept text of `part`, once the session has stopped.
    private func needsTelling(_ part: EditorPart) -> Bool {
        if untold[part] != nil || (part == .body && !late.isEmpty) { return true }
        return pieces(of: part).contains { !isAcknowledged($0) && !wasReported($0) }
    }

    /// Whether `part` holds text that a save could still send.
    private func hasUnsentText(_ part: EditorPart) -> Bool {
        let state = states[part, default: State()]
        if state.sending != nil || (part == .body && !late.isEmpty) { return true }
        guard isUnsaved(part), state.copy == nil else { return false }
        return !same(state.failed, draft(part))
    }

    private func register() {
        guard let unsavedText, registrations.isEmpty else { return }
        for part in EditorPart.allCases {
            registrations[part] = unsavedText.register(
                fieldName(part),
                flush: { [weak self] in
                    guard let self else { return .nothingToSave }
                    return await self.flush(part)
                },
                wentAhead: { [weak self] in self?.quitConfirmed() },
                reported: { [weak self] in self?.told(part) })
        }
    }

    private func unregister() {
        for registration in registrations.values { unsavedText?.unregister(registration) }
        registrations = [:]
    }

    /// Keeps `part` registered after the session stopped, until a flush finds its text in a file and the person has been
    /// told where.
    private func linger(_ part: EditorPart) {
        guard let unsavedText, lingering[part] == nil else { return }
        // Held strongly: nothing else keeps the session, and its text, once its editor has gone.
        lingering[part] = unsavedText.register(
            fieldName(part),
            flush: {
                let outcome = await self.flush(part)
                if case .failed = outcome { return outcome }
                if let registration = self.lingering.removeValue(forKey: part) {
                    self.unsavedText?.unregister(registration)
                }
                return outcome
            }, reported: { self.told(part) })
    }

    /// The name `part` registers with `UnsavedText`: the field and the item, since a quit lists every open item's text.
    private func fieldName(_ part: EditorPart) -> String {
        String(localized: "\(part.fieldName) in “\(itemName)”", bundle: .module)
    }

    private var itemName: String {
        fileTitle.isEmpty ? String(localized: "Untitled", bundle: .module) : fileTitle
    }

    private func renameFields() {
        guard let unsavedText else { return }
        for (part, registration) in registrations { unsavedText.rename(registration, to: fieldName(part)) }
        for (part, registration) in lingering { unsavedText.rename(registration, to: fieldName(part)) }
    }

    // MARK: Text not kept

    /// The text the Marfa does not hold, with why and where it is.
    ///
    /// While the editor shows, that is text the Marfa refused or held or a save could not send, text typed since a save
    /// became a copy, text typed into an item that was deleted, and text that never went to the item, kept in a file.
    /// Text waiting for its pause is not, since closing saves it. Once the session has stopped, it is all text that is
    /// not saved, since a stopped session sends nothing.
    public var unkeptText: [UnkeptText] {
        guard opened else { return [] }
        return EditorPart.allCases.flatMap(pieces(of:))
    }

    /// The unkept text of `part`.
    ///
    /// Text kept in a file of its own belongs to the body.
    private func pieces(of part: EditorPart) -> [UnkeptText] {
        guard opened else { return [] }
        var pieces = [piece(of: part)].compactMap { $0 }
        guard part == .body else { return pieces }
        for text in filed {
            let file = text.file.flatMap { rescue.holds($0, exactly: text.text) ? $0 : nil }
            pieces.append(
                UnkeptText(
                    source: .filed(text.id), field: EditorPart.body.fieldName, text: text.text, reason: text.reason,
                    file: file))
        }
        return pieces
    }

    private func piece(of part: EditorPart) -> UnkeptText? {
        guard isUnsaved(part) else { return nil }
        let state = states[part, default: State()]
        let text = draft(part)
        let reason: String
        if same(state.failed, text) {
            reason = state.reason ?? Self.notSaved
        } else if state.copy != nil {
            reason = Self.heldForCopy
        } else if stopped {
            reason = Self.closedBeforeSaving
        } else if phase == .gone {
            reason = Self.deleted
        } else if state.failed != nil {
            reason = state.reason ?? Self.notSaved
        } else {
            return nil
        }
        return UnkeptText(
            source: .part(part), field: part.fieldName, text: text, reason: reason, file: fileHoldingDraft(part))
    }

    private static func seen(_ piece: UnkeptText) -> Seen? {
        piece.file.map { Seen(text: piece.text, file: $0) }
    }

    private func isAcknowledged(_ piece: UnkeptText) -> Bool {
        guard let seen = Self.seen(piece), let answered = acknowledged[piece.source] else { return false }
        return same(answered.text, seen.text) && answered.file == seen.file
    }

    private func wasReported(_ piece: UnkeptText) -> Bool {
        guard let seen = Self.seen(piece), let told = reported[piece.source] else { return false }
        return same(told.text, seen.text) && told.file == seen.file
    }

    /// Records that the person answered something that named `piece` and its file.
    ///
    /// Text in no file is never acknowledged.
    private func acknowledge(_ piece: UnkeptText) {
        guard let seen = Self.seen(piece) else { return }
        acknowledged[piece.source] = seen
        if case .filed(let id) = piece.source { filed.removeAll { $0.id == id } }
    }

    /// What a flush says of `pieces`: why each is not kept, and where it is.
    private static func describe(_ pieces: [UnkeptText]) -> String {
        pieces.map { piece in
            guard let file = piece.file else { return piece.reason + " " + Self.inNoFile }
            return piece.reason + whereKept(file)
        }
        .joined(separator: " ")
    }

    private static var inNoFile: String {
        String(localized: "It couldn’t be written to a file.", bundle: .module)
    }

    // MARK: Closing

    /// Whether the session holds text the Marfa does not hold that the person has not acknowledged, so closing its
    /// window asks first.
    ///
    /// Close in that dialog acknowledges nothing: the report after closing names each file.
    public var hasTextNotKept: Bool {
        guard opened, !stopped else { return false }
        return unkeptText.contains { !isAcknowledged($0) }
    }

    /// What the close dialog says.
    ///
    /// It names no file, since SwiftUI does not redraw a dialog's message while it shows, and a file can be written
    /// meanwhile.
    static var closeMessage: String {
        String(
            localized:
                "Some of your text isn’t saved to this item. If you close the window, it’s kept in a file, and you’re told where.",
            bundle: .module)
    }

    /// The person chose Quit Anyway after a quit's flush listed this session's text.
    ///
    /// It acknowledges each piece the flush named in a file, while that piece is unchanged.
    public func quitConfirmed() {
        for piece in unkeptText where wasReported(piece) { acknowledge(piece) }
    }

    /// The file this session wrote for `part`, when it holds the text of `part` byte for byte as it is now.
    private func fileHoldingDraft(_ part: EditorPart) -> URL? {
        let text = draft(part)
        guard let file = states[part]?.file, same(file.text, text), rescue.holds(file.url, exactly: text) else {
            return nil
        }
        return file.url
    }

    /// Once the session has stopped, makes sure a file holds each text it could not save, and says what to tell the
    /// person, or gives `nil` when there is nothing to tell.
    ///
    /// The flush counts as one whose report the person sees, so the caller hands the report to ``UnkeptTextReports``,
    /// which makes a quit ask about it until the person has read it, and the session tells of the text no more. Text
    /// that could not go to a file is told of again on every flush.
    public func reportAfterClosing() async -> UnkeptTextReport? {
        guard stopped, let unsavedText else { return nil }
        let parts = EditorPart.allCases.filter { lingering[$0] != nil }
        guard !parts.isEmpty else { return nil }
        let names = Dictionary(uniqueKeysWithValues: parts.map { (fieldName($0), $0.fieldName) })
        let report = await unsavedText.flush(parts.compactMap { lingering[$0] })
        guard !report.canProceed else { return nil }
        let failures = report.failures.map {
            FlushReport.Failure(name: names[$0.name] ?? $0.name, reason: $0.reason)
        }
        let files = parts.flatMap(pieces(of:)).compactMap(\.file).reduce(into: [URL]()) { files, file in
            if !files.contains(file) { files.append(file) }
        }
        return UnkeptTextReport(item: itemName, failures: failures, files: files)
    }

    /// Connects the page that shows the title and the body, and shows it both now.
    public func attach(_ page: any EditorPageDriving) {
        self.page = page
        guard opened else { return }
        page.setTitle(title)
        showBody(body)
    }

    public func detach(_ page: any EditorPageDriving) {
        if self.page === page { self.page = nil }
    }

    // MARK: Reading

    private func read() async {
        do {
            let text = try await document.read()
            // A read the presence started while the first was out finds the item open already.
            guard !opened else { return }
            guard let text else {
                if phase != .ready { phase = .gone }
                return
            }
            open(text)
        } catch {
            // A read of an item the copy has not filled fails, and the document's presence says why.
            if phase != .notHereYet { phase = .unavailable(Self.words(for: error)) }
        }
    }

    private func open(_ text: ItemText) {
        opened = true
        readOnly = text.readOnly
        latest = text
        for part in EditorPart.allCases {
            states[part] = State(held: Self.value(of: part, in: text), version: text.version)
        }
        showTitle(Self.value(of: .title, in: text))
        showBody(Self.value(of: .body, in: text))
        phase = .ready
    }

    /// Puts `text` in the title and in the page's field, in place of whatever the field holds.
    private func showTitle(_ text: String) {
        title = text
        page?.setTitle(text)
    }

    /// The person changed the title in the page's field.
    public func titleEdited(_ text: String) {
        guard opened else { return }
        title = text
    }

    /// Puts `text` in the body and on the page, and remembers the version this showing is based on.
    private func showBody(_ text: String) {
        body = text
        guard let page else { return }
        showing = page.show(text)
        showings[showing] = Showing(text: text, version: states[.body, default: State()].version)
        showings = showings.filter { $0.key > showing - Self.showingsKept }
    }

    private func show(_ part: EditorPart, _ text: String) {
        switch part {
        case .title: showTitle(text)
        case .body: showBody(text)
        }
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
    /// - Parameter generation: The showing the text was typed into, or `nil` for the one now on the page. Text typed
    ///   into a showing the page has since replaced is saved on the version that showing was based on, so the Marfa
    ///   merges it or keeps it as a copy, and never writes it over the newer text. Text from a showing the session no
    ///   longer remembers goes to a file.
    public func bodyEdited(_ markdown: String, generation: Int? = nil) {
        guard opened else { return }
        if let generation, generation != showing {
            reportedLate(markdown, generation: generation)
            return
        }
        body = markdown
        textChanged()
    }

    private func reportedLate(_ text: String, generation: Int) {
        guard let shown = showings[generation] else {
            keepInFile(
                text,
                reason: String(
                    localized:
                        "Some of what you typed reached the editor after it showed newer text, so it wasn’t saved.",
                    bundle: .module))
            return
        }
        guard !same(text, shown.text), !same(text, body) else { return }
        late.append(LateText(text: text, version: shown.version))
        if stopped {
            linger(.body)
            return
        }
        let words = String(
            localized:
                "This item changed on your Marfa while you were editing. Your text is kept, and your changes merge when they save.",
            bundle: .module)
        replaceNotices(
            of: .body, with: Notice(id: UUID(), kind: .changedElsewhere, message: words, part: .body, unsent: nil),
            onlyKind: .changedElsewhere)
        Task { await self.save() }
    }

    private func textChanged() {
        guard opened, EditorPart.allCases.contains(where: isUnsaved) else { return }
        if stopped {
            for part in EditorPart.allCases where isUnsaved(part) { linger(part) }
            return
        }
        debounce?.cancel()
        debounce = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled, let self else { return }
            await self.save()
        }
    }

    // MARK: Flushing

    /// Saves `part` now, and says what became of its text, for a report the person sees.
    ///
    /// The text counts as kept once the Marfa has it or has it queued, or once the person acknowledged it in its file.
    /// Every other piece of ``unkeptText`` fails the flush, named with why and where it is. A later flush of text that
    /// was not kept says so first. `UnsavedText` calls this when the app quits or the person signs out, and after an
    /// editor closes (``reportAfterClosing()``), and each shows its report. What the failure names counts as told only
    /// once `UnsavedText` says the answer reached that report (``told(_:)``), so an answer after its time limit tells
    /// nothing.
    public func flush(_ part: EditorPart) async -> FlushOutcome {
        telling[part] = Telling()
        // Only this flush's report counts for Quit Anyway, not an earlier quit's, even while this flush waits.
        if !stopped { for piece in pieces(of: part) { reported[piece.source] = nil } }
        // The page is asked before the job, as its typing reaches the session, so a page that cannot answer holds up
        // no other job: the other part's flush among them, which a quit waits for too.
        let pageFailure = await askPage(for: part)
        return await serially(.flush) { await self.flushForReport(part, pageFailure: pageFailure) }
    }

    private func flushForReport(_ part: EditorPart, pageFailure: String?) async -> FlushOutcome {
        let outcome = stopped ? keepAfterStopping(part) : await keep(part, shown: true, pageFailure: pageFailure)
        guard let earlier = untold[part] else { return outcome }
        telling[part, default: Telling()].untold = earlier
        if case .failed(let reason) = outcome { return .failed(reason: earlier + " " + reason) }
        return .failed(reason: earlier + Self.whereKept(states[part]?.file?.url))
    }

    /// The latest flush's failure of `part` reached the report the person sees.
    func told(_ part: EditorPart) {
        guard let told = telling.removeValue(forKey: part) else { return }
        reported.merge(told.pieces) { _, new in new }
        if let earlier = told.untold, untold[part] == earlier { untold[part] = nil }
    }

    /// Saves `part` now.
    ///
    /// When the page cannot hand its text over, the text the session holds is still saved, and the flush fails, since
    /// the page may hold more. A flush no one sees (not `shown`) keeps why, for the next flush the person sees.
    private func flush(_ part: EditorPart, shown: Bool) async -> FlushOutcome {
        await keep(part, shown: shown, pageFailure: await askPage(for: part))
    }

    /// Takes what the page holds of `part` that the session has not been told of, and says why when it cannot.
    private func askPage(for part: EditorPart) async -> String? {
        guard opened, !stopped, let page else { return nil }
        switch part {
        case .title:
            switch await page.handOverTitle() {
            case .nothing: return nil
            case .text(let text):
                titleEdited(text)
                return nil
            case .failed(let reason): return reason
            }
        case .body:
            switch await page.handOver() {
            case .nothing: return nil
            case .text(let handed):
                // The answer can come after the page showed newer text, so it goes where a late report goes.
                if handed.generation != showing || !same(handed.markdown, body) {
                    bodyEdited(handed.markdown, generation: handed.generation)
                }
                return nil
            case .failed(let reason): return reason
            }
        }
    }

    /// Saves `part` now, after the page was asked for it, and says whether its text is kept.
    private func keep(_ part: EditorPart, shown: Bool, pageFailure: String?) async -> FlushOutcome {
        guard opened else { return .nothingToSave }
        let outcome = await keep(part)
        guard let pageFailure else { return outcome }
        if !shown { untold[part] = pageFailure }
        if case .failed(let reason) = outcome { return .failed(reason: pageFailure + " " + reason) }
        let place = isUnsaved(part) && secured(part) ? states[part]?.file?.url : nil
        return .failed(reason: pageFailure + Self.whereKept(place))
    }

    /// Saves `part` now, and says whether its text is kept.
    private func keep(_ part: EditorPart) async -> FlushOutcome {
        let before = states[part, default: State()]
        let pending = part == .body && (!late.isEmpty || !filed.isEmpty)
        guard
            isUnsaved(part) || pending || before.queued != nil || before.sending != nil || before.failed != nil
                || before.copy != nil
        else { return .nothingToSave }
        // The save covers every part that changed, so no part still needs the pause's save.
        debounce?.cancel()
        await pass(retrying: false)
        if part == .body { fileUnfiled() }
        if piece(of: part) != nil { _ = secured(part) }
        let unanswered = pieces(of: part).filter { !isAcknowledged($0) }
        guard !unanswered.isEmpty else {
            guard isUnsaved(part), piece(of: part) == nil else { return .kept }
            return .failed(reason: String(localized: "The text didn’t finish saving.", bundle: .module))
        }
        stage(unanswered, of: part)
        return .failed(reason: Self.describe(unanswered))
    }

    /// Makes sure a file holds the text of `part` once the session has stopped, and tells the person where, once.
    ///
    /// A stopped session sends nothing: it no longer hears of newer versions of the item, so a save from it could write
    /// over text saved since, such as by an editor opened on the item again.
    private func keepAfterStopping(_ part: EditorPart) -> FlushOutcome {
        guard opened else { return .nothingToSave }
        if part == .body {
            for text in late {
                let place = rescue.keep(text.text, title: fileTitle, label: EditorPart.body.fieldName)
                filed.append(Filed(id: UUID(), text: text.text, reason: Self.closedBeforeSaving, file: place))
            }
            late = []
            fileUnfiled()
        }
        if isUnsaved(part) { _ = secured(part) }
        let all = pieces(of: part)
        guard !all.isEmpty else { return .nothingToSave }
        let untold = all.filter { !isAcknowledged($0) && !wasReported($0) }
        guard !untold.isEmpty else { return .kept }
        stage(untold, of: part)
        return .failed(reason: Self.describe(untold))
    }

    /// Keeps what a flush of `part` named, for ``told(_:)`` to record once its answer reached the report.
    private func stage(_ pieces: [UnkeptText], of part: EditorPart) {
        for piece in pieces {
            if let seen = Self.seen(piece) { telling[part, default: Telling()].pieces[piece.source] = seen }
        }
    }

    private static var closedBeforeSaving: String {
        String(localized: "The editor closed before this text was saved.", bundle: .module)
    }

    private static var heldForCopy: String {
        String(
            localized: "The Marfa saved your earlier text as a copy, so this text wasn’t saved to the item.",
            bundle: .module)
    }

    private static var deleted: String {
        String(localized: "This item was deleted, so this text wasn’t saved.", bundle: .module)
    }

    private static var notSaved: String {
        String(localized: "The text wasn’t saved.", bundle: .module)
    }

    /// What a notice says after why a save was not kept: the editor still shows the text.
    private static var staysHere: String {
        String(localized: "Your text stays here.", bundle: .module)
    }

    /// Whether a file this session wrote holds exactly the text of `part` now, writing one if none does.
    private func secured(_ part: EditorPart) -> Bool {
        rescueDraft(part) != nil
    }

    /// Writes the text of `part` to a new file, and gives its place.
    @discardableResult
    private func rescueDraft(_ part: EditorPart) -> URL? {
        rescue(part, text: draft(part))
    }

    /// The place of a file that holds exactly `text` of `part`: the one this session wrote for the part, or else a new
    /// one, which takes the place of the earlier file in the session and in every notice.
    ///
    /// The earlier file is removed only while it holds what the session wrote; one the person changed stays beside the
    /// new one.
    private func rescue(_ part: EditorPart, text: String) -> URL? {
        if let file = states[part]?.file, same(file.text, text), rescue.holds(file.url, exactly: text) {
            return file.url
        }
        guard let url = rescue.keep(text, title: fileTitle, label: part.fieldName) else { return nil }
        let earlier = states[part]?.file
        states[part, default: State()].file = Rescued(url: url, text: text)
        if let earlier {
            // A file removed outside the app can free its name for the new one.
            if earlier.url != url { rescue.release(earlier.url, holding: earlier.text) }
            repoint(earlier.url, to: url)
        }
        return url
    }

    /// Lets go of the file this session wrote for `part`, when it holds `text`.
    private func release(_ part: EditorPart, holding text: String) {
        guard let file = states[part]?.file, same(file.text, text) else { return }
        forget(part)
    }

    /// Lets go of the file this session wrote for `part`, whose text is saved or in the copy.
    ///
    /// The file is removed, and every notice stops naming it, only while it holds what the session wrote. A file the
    /// person changed, or one that cannot be read, stays where it is, and a notice that names it still does.
    private func forget(_ part: EditorPart) {
        guard let file = states[part]?.file else { return }
        states[part]?.file = nil
        if rescue.release(file.url, holding: file.text) || !FileManager.default.fileExists(atPath: file.url.path) {
            repoint(file.url, to: nil)
        }
    }

    /// Makes every notice that names the file at `old` name `new` instead, so none points to a file that is gone.
    private func repoint(_ old: URL, to new: URL?) {
        for index in notices.indices where notices[index].file == old {
            notices[index].message = notices[index].message.replacingOccurrences(
                of: Self.whereKept(old), with: Self.whereKept(new))
            notices[index].file = new
        }
    }

    /// Text that is not the item's, kept in a file the session never removes, and the person is told.
    ///
    /// It stays unkept until the person dismisses its notice, or answers Quit Anyway after a quit named it.
    private func keepInFile(_ text: String, reason: String, kind: Notice.Kind = .keptInFile) {
        let place = rescue.keep(text, title: fileTitle, label: EditorPart.body.fieldName)
        let id = UUID()
        filed.append(Filed(id: id, text: text, reason: reason, file: place))
        notices.append(
            Notice(
                id: id, kind: kind, message: reason + Self.whereKept(place), part: nil,
                unsent: DocumentEdit(body: text), file: place))
    }

    /// Writes text that never went to the item again where its file is missing, and says whether each now has one.
    @discardableResult
    private func fileUnfiled() -> Bool {
        for index in filed.indices {
            let text = filed[index]
            if let file = text.file, rescue.holds(file, exactly: text.text) { continue }
            guard let place = rescue.keep(text.text, title: fileTitle, label: EditorPart.body.fieldName) else {
                continue
            }
            filed[index].file = place
            if let notice = notices.firstIndex(where: { $0.id == text.id }) {
                notices[notice].file = place
                notices[notice].message = text.reason + Self.whereKept(place)
            }
        }
        return filed.allSatisfy { $0.file != nil }
    }

    private var fileTitle: String {
        let typed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? states[.title, default: State()].held : typed
    }

    private static func whereKept(_ place: URL?) -> String {
        guard let place else { return "" }
        return " " + String(localized: "A copy of your text is in \(place.path).", bundle: .module)
    }

    // MARK: Saving

    /// Saves the parts that changed.
    ///
    /// Text typed while an earlier save of the same part waits in the queue goes to the queue too, on the version both
    /// were read at: the Marfa's core moves it onto the version the earlier save makes once that is accepted.
    public func save() async {
        await serially(.pass) { await self.pass(retrying: false) }
    }

    /// Sends the text a save did not keep once more.
    public func tryAgain() async {
        await serially(.pass) { await self.pass(retrying: true) }
    }

    /// Runs `work` as one job, once every job before it has ended, and gives its result.
    ///
    /// The job runs in the caller's task, at once when no job runs, and to its end even when the caller is cancelled,
    /// since a save that stops halfway can lose its answer. A job that ends hands its turn to the next one.
    @discardableResult
    private func serially<Value>(_ job: Job, _ work: () async -> Value) async -> Value {
        let task = withUnsafeCurrentTask { $0?.hashValue }
        assert(task == nil || task != jobTask, "A job of the session waited for another job, which waits for it.")
        return await withTaskCancellationShield {
            if busy {
                await withCheckedContinuation { turns.append((job, $0)) }
            } else {
                busy = true
            }
            running = job
            jobTask = task
            let value = await work()
            running = nil
            jobTask = nil
            if turns.isEmpty { busy = false } else { turns.removeFirst().turn.resume() }
            return value
        }
    }

    private func pass(retrying: Bool) async {
        guard opened, !stopped else { return }
        while !late.isEmpty { await send(late.removeFirst()) }
        let ready = EditorPart.allCases.filter { part in
            let state = states[part, default: State()]
            let text = draft(part)
            guard !same(text, state.queued ?? state.held) else { return false }
            if state.copy != nil {
                holdForCopy(part)
                return false
            }
            return retrying || !same(state.failed, text)
        }
        guard !ready.isEmpty else { return }
        // The core moves an edit behind one that becomes a copy onto that copy only when the edit changes nothing but
        // the fields the copy keeps (`queue-and-verdicts/edit-follows-copy`). An edit that also changed the title would
        // stay on the item and could make a second copy, so behind a queued save each part goes on its own.
        let behind = ready.contains { states[$0]?.queued != nil }
        for group in behind ? ready.map({ [$0] }) : [ready] { await send(parts: group) }
        removeNotices { $0.kind == .changedElsewhere && !isUnsaved($0.part ?? .body) }
    }

    /// Saves the text of `group` in one edit.
    private func send(parts group: [EditorPart]) async {
        var edit = DocumentEdit()
        var base = Int64.max
        var behindQueued = false
        for part in group {
            let state = states[part, default: State()]
            switch part {
            case .title: edit.title = draft(part)
            case .body: edit.body = draft(part)
            }
            base = min(base, state.version)
            behindQueued = behindQueued || state.queued != nil
        }
        if behindQueued { base = await landed(edit, on: base) }
        for (part, text) in parts(of: edit) { states[part, default: State()].sending = text }
        let outcome: SaveOutcome?
        let failure: (any Error)?
        do {
            outcome = try await document.save(edit, readAt: base)
            failure = nil
        } catch {
            outcome = nil
            failure = error
        }
        for (part, _) in parts(of: edit) { states[part, default: State()].sending = nil }
        if let outcome { await handle(outcome, for: edit) }
        if let failure { keepUnsent(edit, kind: .couldNotKeep, reason: Self.couldNotKeep(failure)) }
    }

    /// The version to base `edit` on when earlier text of its parts waits in the queue.
    ///
    /// Once the copy holds that earlier text at a later version, the earlier save has landed, and the edit is based on
    /// the version it made. Otherwise both stay on the version they were read at.
    private func landed(_ edit: DocumentEdit, on base: Int64) async -> Int64 {
        guard let current = try? await document.read(), current.version > base else { return base }
        for (part, _) in parts(of: edit) {
            let state = states[part, default: State()]
            guard same(Self.value(of: part, in: current), state.queued ?? state.held) else { return base }
        }
        return current.version
    }

    private func send(_ text: LateText) async {
        let edit = DocumentEdit(body: text.text)
        do {
            let outcome = try await document.save(edit, readAt: text.version)
            lateAnswered(outcome, text: text.text)
        } catch {
            lateNotKept(text.text, reason: Self.couldNotKeep(error))
        }
    }

    private func lateAnswered(_ outcome: SaveOutcome, text: String) {
        switch outcome {
        case .saved, .merged:
            // The item's new text reaches the session as an update.
            break
        case .queued:
            lateQueued.append(text)
        case .keptAsCopy(let copyID, _):
            let words = String(
                localized: "The Marfa kept its own text for this item, and saved yours as a copy.", bundle: .module)
            replaceNotices(
                of: nil, with: Notice(id: UUID(), kind: .keptAsCopy(copyID), message: words, part: nil, unsent: nil),
                onlyKind: .keptAsCopy(copyID))
        case .held(let unsent), .refused(let unsent):
            lateNotKept(text, reason: unsent.reason)
        }
    }

    private func lateNotKept(_ text: String, reason: String) {
        let words =
            reason.hasSuffix(".") || reason.hasSuffix("?") || reason.hasSuffix("!") ? reason : reason + "."
        keepInFile(text, reason: words)
    }

    private func settled(_ settlement: SaveSettlement) async {
        if settlement.edit.title == nil, let body = settlement.edit.body,
            let index = lateQueued.firstIndex(where: { same($0, body) })
        {
            lateQueued.remove(at: index)
            lateAnswered(settlement.outcome, text: body)
            return
        }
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
            let made = await versionMade(by: edit, answered: version)
            for (part, text) in parts(of: edit) { accepted(part, text, version: made) }
            await catchUp()
        case .queued:
            for (part, text) in parts(of: edit) {
                states[part, default: State()].queued = text
            }
        case .keptAsCopy(let copyID, _):
            for (part, text) in parts(of: edit) { await keptAsCopy(part, text, copyID: copyID) }
            noticeCopy(copyID)
        case .held(let unsent):
            keepUnsent(unsent.edit.isEmpty ? edit : unsent.edit, kind: .held, reason: unsent.reason)
        case .refused(let unsent):
            keepUnsent(unsent.edit.isEmpty ? edit : unsent.edit, kind: .refused, reason: unsent.reason)
        }
    }

    /// The version a save of `edit` made, when its answer gave the version the save was based on instead.
    ///
    /// The data layer answers so when the Marfa's answer carries no version. The copy then holds the edit at the version
    /// the write made: the next save is based on that one, or the Marfa would take it for a change made over an older
    /// text and keep it as a copy. A copy that does not hold exactly the edit's text leaves the answer's version.
    private func versionMade(by edit: DocumentEdit, answered version: Int64) async -> Int64 {
        let parts = parts(of: edit)
        guard parts.contains(where: { version <= states[$0.part, default: State()].version }),
            let current = try? await document.read(), current.version > version,
            parts.allSatisfy({ same(Self.value(of: $0.part, in: current), $0.text) })
        else { return version }
        return current.version
    }

    /// The Marfa holds `text` at `version`, the version this write made.
    ///
    /// A later change reaches the session as an update, so the version is never raised past this one.
    ///
    /// A save queued before an earlier one became a copy can still land on the item. The item then holds this text, so
    /// what is typed since goes to the item again, and the copy's notice no longer says it does not.
    ///
    /// A failure ends here unless the editor still holds exactly the text that failed: newer text of the part is saved,
    /// and text typed since is not known to fail. Its file goes, as a saved text's does.
    private func accepted(_ part: EditorPart, _ text: String, version: Int64) {
        var state = states[part, default: State()]
        if same(state.queued, text) { state.queued = nil }
        let copy = state.copy
        state.copy = nil
        state.held = text
        if version > state.version { state.version = version }
        let failed = state.failed
        let failureEnds = failed != nil && !same(failed, draft(part))
        if same(failed, text) || failureEnds {
            state.failed = nil
            state.reason = nil
        }
        states[part] = state
        if same(draft(part), text) { forget(part) }
        if failureEnds, let failed { release(part, holding: failed) }
        removeNotices { $0.part == part && $0.canTryAgain && (!isUnsaved(part) || failureEnds) }
        if let copy {
            noticeCopy(copy)
            if isUnsaved(part) { textChanged() }
        }
    }

    /// Takes up the newest change the session heard of while it was saving, which its own save's answer leaves out.
    private func catchUp() async {
        guard let latest, !hasQueued,
            EditorPart.allCases.contains(where: { latest.version > states[$0, default: State()].version })
        else { return }
        await received(latest)
    }

    /// The Marfa kept its own text, so the person's is in a copy.
    ///
    /// Where nothing was typed since, the editor shows what the item holds now. Text typed since is held: it goes to a
    /// file on each pause, never to the item on the version the copy was made from. A save queued before the copy that
    /// follows it there leaves nothing held, so the editor goes back to the item.
    private func keptAsCopy(_ part: EditorPart, _ text: String, copyID: String) async {
        var state = states[part, default: State()]
        if same(state.queued, text) { state.queued = nil }
        if same(state.failed, text) {
            state.failed = nil
            state.reason = nil
        }
        states[part] = state
        release(part, holding: text)
        guard same(draft(part), text) else {
            states[part]?.copy = copyID
            holdForCopy(part)
            return
        }
        let current = try? await document.read()
        // Text typed while the item was read is held as if it had been typed before the answer.
        guard same(draft(part), text) else {
            states[part]?.copy = copyID
            holdForCopy(part)
            return
        }
        guard let current else {
            states[part]?.copy = nil
            return
        }
        let held = Self.value(of: part, in: current)
        // A change to the title may still be on its way from the page, and is held as text typed since is.
        if part == .title, let page, await page.offerTitle(held, replacing: text) != .shown {
            states[part]?.copy = copyID
            holdForCopy(part)
            return
        }
        states[part]?.copy = nil
        var after = states[part, default: State()]
        after.held = held
        after.version = current.version
        states[part] = after
        switch part {
        // The page's field shows it already, and what was typed over it since stays.
        case .title: if same(title, text) { title = held }
        case .body: showBody(held)
        }
    }

    /// Keeps the text of a part whose earlier text went to a copy in a file, and says so in the copy's notice.
    private func holdForCopy(_ part: EditorPart) {
        guard let copyID = states[part]?.copy else { return }
        rescueDraft(part)
        noticeCopy(copyID)
    }

    private func noticeCopy(_ copyID: String) {
        let held = EditorPart.allCases.filter { states[$0]?.copy == copyID }
        var words = String(
            localized: "The Marfa kept its own text for this item, and saved yours as a copy.", bundle: .module)
        var unsent: DocumentEdit?
        var file: URL?
        if !held.isEmpty {
            words +=
                " "
                + String(
                    localized:
                        "What you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text.",
                    bundle: .module)
            unsent = DocumentEdit(
                title: held.contains(.title) ? title : nil, body: held.contains(.body) ? body : nil)
            file = held.compactMap { states[$0]?.file?.url }.last
            words += Self.whereKept(file)
        }
        replaceNotices(
            of: nil,
            with: Notice(id: UUID(), kind: .keptAsCopy(copyID), message: words, part: nil, unsent: unsent, file: file),
            onlyKind: .keptAsCopy(copyID))
    }

    /// Shows what the item holds in place of text typed since a save became a copy.
    ///
    /// That text stays in its file.
    public func showItemText() async {
        await serially(.showItemText) { await self.showingItemText() }
    }

    private func showingItemText() async {
        let held = EditorPart.allCases.filter { states[$0]?.copy != nil }
        guard !held.isEmpty, let current = try? await document.read() else { return }
        // A change to the title still on its way from the page arrives first, so it is replaced with the rest of
        // what the person chose to replace, and is not taken afterwards for typing over the item's title.
        if held.contains(.title), let page, case .text(let text) = await page.handOverTitle() { titleEdited(text) }
        latest = current
        for part in held {
            let state = State(held: Self.value(of: part, in: current), version: current.version)
            states[part] = state
            show(part, state.held)
        }
        removeNotices { notice in
            if case .keptAsCopy = notice.kind { return true }
            return notice.part.map(held.contains) ?? false
        }
    }

    /// Text that was not kept: it stays in the editor and in a file, and the person is told why.
    private func keepUnsent(_ edit: DocumentEdit, kind: Notice.Kind, reason: String) {
        for (part, text) in parts(of: edit) {
            var state = states[part, default: State()]
            if same(state.queued, text) { state.queued = nil }
            state.failed = text
            state.reason = reason
            states[part] = state
            let place = rescue(part, text: text)
            replaceNotices(
                of: part,
                with: Notice(
                    id: UUID(), kind: kind, message: reason + " " + Self.staysHere + Self.whereKept(place), part: part,
                    unsent: DocumentEdit(title: part == .title ? text : nil, body: part == .body ? text : nil),
                    file: place))
        }
    }

    private static func couldNotKeep(_ error: any Error) -> String {
        String(localized: "The text couldn’t be kept: \(words(for: error))", bundle: .module)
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
        if text.version >= (latest?.version ?? 0) { latest = text }
        readOnly = text.readOnly
        // The Marfa shows a save of this editor at once, and may take it back: nothing is replaced until it answers.
        guard !hasQueued else {
            heldBack = text
            return
        }
        // No save can be queued while the page answers for the title: saves are jobs too.
        let titleIsSettled = await offerTitle(of: text)
        for part in EditorPart.allCases where !(part == .title && titleIsSettled) {
            let incoming = Self.value(of: part, in: text)
            var state = states[part, default: State()]
            // An update older than what the part is based on is already overtaken.
            if text.version < state.version || state.copy != nil { continue }
            if same(incoming, state.held) || same(incoming, state.sending) { continue }
            if same(incoming, draft(part)) {
                state.held = incoming
                state.version = text.version
                state.failed = nil
                state.reason = nil
                states[part] = state
                release(part, holding: incoming)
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
            show(part, incoming)
        }
    }

    /// Whether a change made elsewhere would replace the title the session holds: the title is newer, is not the
    /// session's own, and nothing the session knows of is unsaved.
    private func wouldReplaceTitle(with text: ItemText) -> Bool {
        let incoming = Self.value(of: .title, in: text)
        let state = states[.title, default: State()]
        if text.version < state.version || state.copy != nil { return false }
        if same(incoming, state.held) || same(incoming, state.sending) || same(incoming, title) { return false }
        return !isUnsaved(.title) && state.failed == nil
    }

    /// Asks the page to take the title of a change made elsewhere, and says whether that settled the title.
    ///
    /// The session can hold an older title than the page's field: a change the person just made may still be on its
    /// way. So the page takes the title only while its field holds the one the session has, or holds nothing the
    /// person typed since the session last showed a title there, as after an earlier offer the page took too late for
    /// the session to hear. When it refuses, the typing has reached the session, which then keeps it as it keeps any
    /// unsaved typing. With no page, or nothing to replace, the title is not settled here.
    private func offerTitle(of text: ItemText) async -> Bool {
        guard let page, wouldReplaceTitle(with: text) else { return false }
        let incoming = Self.value(of: .title, in: text)
        let expected = title
        switch await page.offerTitle(incoming, replacing: expected) {
        case .typed:
            // The typing is the session's draft now, and is kept as unsaved typing is. Should its report still be on
            // its way, the title is left alone until it comes.
            return same(title, expected)
        case .composing, .unanswered:
            offerTitleAgain()
            return true
        case .shown:
            // Only a job changes the title's version or copy, so both are as `wouldReplaceTitle` found them.
            var state = states[.title, default: State()]
            state.held = incoming
            state.version = text.version
            states[.title] = state
            // A title that changed meanwhile was typed over `incoming`, so it stays, to be saved on this version.
            if same(title, expected) { title = incoming }
            return true
        }
    }

    /// Takes up the newest change again once the page can take it: an input method has finished composing in the
    /// title, or the page answers again.
    private func offerTitleAgain() {
        guard titleRetry == nil else { return }
        titleRetry = Task { [weak self] in
            try? await Task.sleep(for: Self.titleRetryDelay)
            guard !Task.isCancelled, let self else { return }
            self.titleRetry = nil
            await self.serially(.titleRetry) {
                if let latest = self.latest, !self.stopped { await self.received(latest) }
            }
        }
    }

    private func presenceChanged(_ state: DocumentPresence) async {
        switch state {
        case .here:
            if !opened {
                await read()
            } else if phase == .gone {
                phase = .ready
                removeNotices { $0.kind == .deleted }
                // Text typed while the item was in the Bin goes to it now it is back.
                await pass(retrying: true)
            }
        case .notHereYet:
            if !opened { phase = .notHereYet }
        case .unavailable(let reason):
            // An open item keeps its text and goes on saving; only one not open yet says why it can't be read.
            if !opened { phase = .unavailable(reason) }
        case .gone:
            phase = .gone
            // An item that was never open has no text to keep, and shows that it was not found.
            guard opened else { return }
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

    /// Keeps text the page refused in a new file, and tells the person in a notice of its own.
    public func keepRefusedText(_ text: String) {
        guard !text.isEmpty else { return }
        keepInFile(
            text,
            reason: String(
                localized:
                    "Some of what you typed reached a folded section, so the editor opened it and didn’t take the text.",
                bundle: .module),
            kind: .foldedText)
    }

    /// Removes `notice`, which acknowledges the unkept text it names in the file it names, as that text is now.
    public func dismiss(_ notice: Notice) {
        removeNotices { $0.id == notice.id }
        for piece in unkeptText where names(notice, piece) { acknowledge(piece) }
    }

    /// Whether `notice` names `piece`: the same text, in the same file.
    private func names(_ notice: Notice, _ piece: UnkeptText) -> Bool {
        guard let file = piece.file, notice.file == file else { return false }
        switch piece.source {
        case .filed(let id): return notice.id == id
        case .part(let part):
            let unsent = part == .title ? notice.unsent?.title : notice.unsent?.body
            return (notice.part == part || notice.part == nil) && same(unsent, piece.text)
        }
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
