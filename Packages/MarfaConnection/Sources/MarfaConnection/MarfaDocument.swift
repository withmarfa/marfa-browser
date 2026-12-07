import BrowserCore
import Foundation
import Marfa
import Synchronization

/// The saves one document made that have no answer yet, so each answer is told to that document's editor once, with
/// the text it belongs to.
///
/// Each document has its own, so an answer never reaches another editor of the same item, or one that opened the item
/// again after the editor that saved it closed. A save records its write before it reads the queue. An answer the
/// settlements see before the save has told the editor it is queued is kept for the save, which reports it itself; an
/// answer seen after is the settlements' to report.
final class SettlementLedger: Sendable {
    struct Entry: Sendable {
        var edit: DocumentEdit
        /// The version the editor read, which the edit was based on.
        var readAt: Int64
        /// Whether the editor was told the save is queued, so its answer is reported through the settlements.
        var told = false
        /// The answered write, when the settlements saw it before the save was told as queued.
        var seen: QueuedWrite?
    }

    /// What the save tells the editor once it found no answer of its own.
    enum Told: Equatable {
        /// The save is queued, and its answer comes through the settlements.
        case told
        /// The settlements saw this answer first.
        case answered(QueuedWrite)
    }

    private let entries = Mutex<[String: Entry]>([:])

    func record(write: String, edit: DocumentEdit, readAt: Int64) {
        entries.withLock { $0[write] = Entry(edit: edit, readAt: readAt) }
    }

    /// Marks the save of `write` as told to the editor as queued, unless its answer was already seen.
    func tellQueued(_ write: String) -> Told {
        entries.withLock { entries in
            guard var entry = entries[write] else { return .told }
            if let seen = entry.seen {
                entries[write] = nil
                return .answered(seen)
            }
            entry.told = true
            entries[write] = entry
            return .told
        }
    }

    /// Takes the answer to `write`: the entry when the editor was told the save is queued, for the settlements to
    /// report, or `nil` after keeping the answer for the save, which has not told the editor yet.
    @discardableResult
    func noteAnswered(_ write: QueuedWrite) -> Entry? {
        entries.withLock { entries in
            guard var entry = entries[write.id] else { return nil }
            if entry.told {
                entries[write.id] = nil
                return entry
            }
            entry.seen = write
            entries[write.id] = entry
            return nil
        }
    }

    /// Removes the entry for `write`, and answers it when it was still there.
    func claim(_ write: String) -> Entry? {
        entries.withLock { $0.removeValue(forKey: write) }
    }

    var waiting: [String: Entry] {
        entries.withLock { $0 }
    }
}

/// An ``ItemDocument`` over one item of a working copy.
///
/// It reads the item's title and body by its type's `title_field` and `body_field`, byte for byte. A save sends only the
/// fields that changed, based on the version the editor read, and says where the text went; no outcome drops it.
public struct MarfaDocument: ItemDocument, DocumentPresenceReporting {
    public let id: String

    private let copy: WorkingCopy
    private let keeper: any CopyKeeping
    private let ledger: SettlementLedger
    private let patience: Duration

    init(id: String, copy: WorkingCopy, keeper: any CopyKeeping, patience: Duration) {
        self.id = id
        self.copy = copy
        self.keeper = keeper
        ledger = SettlementLedger()
        self.patience = patience
    }

    /// The item as it is now, or `nil` when the copy does not hold it, as after it was deleted.
    ///
    /// Throws ``DataError/notHereYet`` before the copy has the item, and never `hydrationIncomplete`.
    public func read() async throws -> ItemText? {
        guard let item = try await held() else { return nil }
        return Self.text(of: item)
    }

    /// Saves `edit`, read at `version`.
    ///
    /// While the copy takes a new sign-in it asks again for up to the document's patience, then holds the edit: the
    /// write was not made, so the text stays with the editor for the next save.
    public func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        guard !edit.isEmpty else { return .saved(version: version) }
        let write: QueuedWrite
        do {
            switch try await KeyChange.retrying(for: patience, { try await queue(edit, readAt: version) }) {
            case .answered(let outcome): return outcome
            case .queued(let queued): write = queued
            }
        } catch MarfaError.keyChanging {
            return .held(UnsentEdit(edit: edit, reason: SaveWords.keyChanging))
        }
        ledger.record(write: write.id, edit: edit, readAt: version)
        await send()
        return await outcome(of: write.id, edit: edit, readAt: version)
    }

    /// What one try to queue a save came to.
    private enum Queuing {
        /// The save ended here, with this outcome.
        case answered(SaveOutcome)
        case queued(QueuedWrite)
    }

    /// Reads the item and queues the change, in one try.
    ///
    /// Rethrows `keyChanging`, which comes before the copy does anything, so the try can be made again whole.
    private func queue(_ edit: DocumentEdit, readAt version: Int64) async throws -> Queuing {
        let item: Item
        do {
            guard let held = try await copy.items.get(id) else {
                return .answered(.refused(UnsentEdit(edit: edit, reason: SaveWords.gone)))
            }
            item = held
            if held.unreadableProperties != nil {
                return .answered(.held(UnsentEdit(edit: edit, reason: SaveWords.notHereYet)))
            }
        } catch let error as MarfaError {
            if case .keyChanging = error { throw error }
            if case .closed = error { return .answered(.held(UnsentEdit(edit: edit, reason: SaveWords.closing))) }
            return .answered(
                error.isHydrationNeeded
                    ? .held(UnsentEdit(edit: edit, reason: SaveWords.notHereYet))
                    : .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(error))))
        }
        do {
            let fields = try await copy.catalog.itemType(item.type)
            let change = Self.change(edit, titleField: fields.titleField, bodyField: fields.bodyField, version: version)
            return .queued(try await keeper.write { [id] copy in try await copy.items.updateAsRead(id, change) })
        } catch let error as MarfaError {
            if case .keyChanging = error { throw error }
            return .answered(Self.refusedAtQueue(error, edit: edit))
        }
    }

    public func updates() -> AsyncStream<ItemText> {
        let (stream, continuation) = AsyncStream<ItemText>.makeStream()
        let copy = copy
        let id = id
        let updates = copy.updates()
        let task = Task {
            // No first read to compare with: a change that lands before it would be taken as the starting text and
            // never reach the editor.
            var last: ItemText?
            for await update in updates {
                guard Self.touches(update, id) else { continue }
                guard let item = try? await copy.items.get(id) else { continue }
                let text = Self.text(of: item)
                if text != last {
                    last = text
                    continuation.yield(text)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func settlements() -> AsyncStream<SaveSettlement> {
        let (stream, continuation) = AsyncStream<SaveSettlement>.makeStream()
        let (copy, id, ledger) = (copy, id, ledger)
        let updates = copy.updates()
        let task = Task {
            for await update in updates {
                guard Self.touchesQueue(update) else { continue }
                for settlement in await Self.answered(copy: copy, item: id, ledger: ledger) {
                    continuation.yield(settlement)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    public func presence() -> AsyncStream<DocumentPresence> {
        let (stream, continuation) = AsyncStream<DocumentPresence>.makeStream()
        let (copy, id) = (copy, id)
        let updates = copy.updates()
        let task = Task {
            var last = await Self.presence(copy: copy, id: id)
            continuation.yield(last)
            for await update in updates {
                guard Self.touches(update, id) || update.connection != .connecting else { continue }
                let now = await Self.presence(copy: copy, id: id)
                if now != last {
                    last = now
                    continuation.yield(now)
                }
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    // MARK: Reading

    private func held() async throws -> Item? {
        let item: Item?
        do {
            item = try await copy.items.get(id)
        } catch let error as MarfaError where error.isHydrationNeeded {
            throw DataError.notHereYet
        }
        if let item, item.unreadableProperties != nil { throw DataError.notHereYet }
        return item
    }

    static func text(of item: Item) -> ItemText {
        ItemText(id: item.id, title: item.title, body: item.body, version: item.version, readOnly: item.readOnly)
    }

    static func presence(copy: WorkingCopy, id: String) async -> DocumentPresence {
        do {
            guard let item = try await copy.items.get(id) else { return .gone }
            return item.unreadableProperties == nil ? .here : .notHereYet
        } catch let error as MarfaError where error.isHydrationNeeded {
            return .notHereYet
        } catch {
            return .unavailable(reason: error.localizedDescription)
        }
    }

    private static func touches(_ update: CopyUpdate, _ id: String) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.rows.items.contains(id) || parts.rows.removedItems.contains(id)
        }
    }

    private static func touchesQueue(_ update: CopyUpdate) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.queue
        }
    }

    // MARK: Saving

    /// The edit that changes only the fields `edit` names.
    static func change(_ edit: DocumentEdit, titleField: String?, bodyField: String?, version: Int64) -> Edit {
        var properties = JSONObject()
        if let title = edit.title { properties[titleField ?? "title"] = .string(title) }
        if let body = edit.body { properties[bodyField ?? "body"] = .string(body) }
        return Edit(properties: properties, baseVersion: version)
    }

    /// Sends what was written at once rather than after the keeper's short wait, and waits only as long as the editor
    /// should: a Marfa that is slow to answer leaves the save queued, and the send carries on.
    private func send() async {
        let keeper = keeper
        let patience = patience
        let first = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        Task {
            _ = await keeper.sendNow()
            first.continuation.yield()
        }
        let timer = Task {
            try? await Task.sleep(for: patience)
            first.continuation.yield()
        }
        for await _ in first.stream { break }
        timer.cancel()
    }

    /// What became of the save of `write`, from the queue as it is now.
    ///
    /// A write that is answered is reported at once. A queue that cannot be read leaves the save queued, since the
    /// write is already kept. A write that left the queue without an answer was withdrawn or discarded, and is not
    /// reported as saved.
    private func outcome(of write: String, edit: DocumentEdit, readAt: Int64) async -> SaveOutcome {
        let queue: [QueuedWrite]
        do {
            queue = try await copy.queue.all()
        } catch {
            return await told(write, edit: edit, readAt: readAt)
        }
        guard let queued = queue.first(where: { $0.id == write }) else {
            _ = ledger.claim(write)
            return .refused(UnsentEdit(edit: edit, reason: SaveWords.noAnswer))
        }
        guard let outcome = Self.outcome(of: queued, edit: edit, item: id, readAt: readAt) else {
            return await told(write, edit: edit, readAt: readAt)
        }
        _ = ledger.claim(write)
        await forget([queued])
        return outcome
    }

    /// Tells the editor the save is queued, or reports the answer the settlements saw first.
    private func told(_ write: String, edit: DocumentEdit, readAt: Int64) async -> SaveOutcome {
        switch ledger.tellQueued(write) {
        case .told:
            return .queued
        case .answered(let answered):
            await forget([answered])
            return Self.outcome(of: answered, edit: edit, item: id, readAt: readAt) ?? .queued
        }
    }

    private func forget(_ writes: [QueuedWrite]) async {
        let finished = writes.filter { $0.verdict.map(Self.isFinished) ?? false }.map(\.id)
        guard !finished.isEmpty else { return }
        _ = try? await copy.queue.forgetAnswered(ids: finished)
    }

    static func isFinished(_ verdict: Verdict) -> Bool {
        switch verdict {
        case .accepted, .merged, .conflicted: true
        case .refused, .blocked, .dead: false
        }
    }

    /// What became of a save, from its queued write's verdict and answer, or `nil` while it has no verdict.
    ///
    /// The version is the one the write's own answer gives. An answer without one falls back to `readAt`, the version
    /// the edit was based on, so the editor never claims a version it did not see. An edit the package moved to a
    /// conflicted copy names that copy as its item, and is reported as kept there.
    static func outcome(of write: QueuedWrite, edit: DocumentEdit, item: String, readAt: Int64) -> SaveOutcome? {
        guard let verdict = write.verdict else { return nil }
        let version = write.answer?.object?["item"]?.object?["version"]?.integer ?? readAt
        if let target = write.itemId, target != item {
            switch verdict {
            case .accepted, .merged:
                let fields = write.body["properties"]?.object.map { Array($0.keys).sorted() } ?? []
                return .keptAsCopy(copyID: target, fields: fields)
            case .conflicted, .refused, .blocked, .dead:
                break
            }
        }
        switch verdict {
        case .accepted:
            return .saved(version: version)
        case .merged(let fields):
            return .merged(version: version, fields: fields)
        case .conflicted(let sibling, let fields, _):
            guard let sibling else {
                return .refused(UnsentEdit(edit: edit, reason: SaveWords.keptItsOwn))
            }
            return .keptAsCopy(copyID: sibling, fields: fields)
        case .refused(let refusal):
            if let limit = refusal.requestLimit {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.tooLarge(size: limit.size, limit: limit.limit)))
            }
            if refusal.code == SaveWords.overRequestLimit {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.tooLarge))
            }
            return .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(refusal)))
        case .blocked(let reason, let refusal):
            if let limit = refusal?.requestLimit {
                return .held(UnsentEdit(edit: edit, reason: SaveWords.tooLarge(size: limit.size, limit: limit.limit)))
            }
            return .held(UnsentEdit(edit: edit, reason: SaveWords.blocked(reason, refusal: refusal)))
        case .dead:
            return .held(UnsentEdit(edit: edit, reason: SaveWords.dead))
        }
    }

    /// What became of a save the copy would not queue.
    ///
    /// A save over the server's request limit is held with its size in words; the copy says the sizes only in its
    /// message. A save made while the copy closes or signs out, outside the sign-out's own save of the text fields, is
    /// held, so its text stays with the editor for that save or the next.
    static func refusedAtQueue(_ error: MarfaError, edit: DocumentEdit) -> SaveOutcome {
        if case .closed = error { return .held(UnsentEdit(edit: edit, reason: SaveWords.closing)) }
        if case .keyChanging = error { return .held(UnsentEdit(edit: edit, reason: SaveWords.keyChanging)) }
        if case .validation(SaveWords.overRequestLimit, let message, _, _) = error {
            let numbers = message.matches(of: /\d[\d,]*/).compactMap { UInt64($0.output.filter(\.isNumber)) }
            let reason =
                numbers.count >= 2 ? SaveWords.tooLarge(size: numbers[0], limit: numbers[1]) : SaveWords.tooLarge
            return .held(UnsentEdit(edit: edit, reason: reason))
        }
        return .refused(UnsentEdit(edit: edit, reason: SaveWords.refused(error)))
    }

    /// The saves in `ledger` the queue has answered since they were told as queued, each with its edit.
    ///
    /// An answer to a save not yet told as queued is kept for that save. A save told as queued whose write left the
    /// queue without an answer is reported as not saved.
    static func answered(copy: WorkingCopy, item: String, ledger: SettlementLedger) async -> [SaveSettlement] {
        let waiting = ledger.waiting
        guard !waiting.isEmpty, let queue = try? await copy.queue.all() else { return [] }
        var settlements: [SaveSettlement] = []
        var answered: [QueuedWrite] = []
        for (id, entry) in waiting.sorted(by: { $0.key < $1.key }) {
            guard let write = queue.first(where: { $0.id == id }) else {
                if entry.told, let claimed = ledger.claim(id) {
                    settlements.append(
                        SaveSettlement(
                            edit: claimed.edit,
                            outcome: .refused(UnsentEdit(edit: claimed.edit, reason: SaveWords.noAnswer))))
                }
                continue
            }
            guard write.verdict != nil, let claimed = ledger.noteAnswered(write),
                let outcome = outcome(of: write, edit: claimed.edit, item: item, readAt: claimed.readAt)
            else { continue }
            answered.append(write)
            settlements.append(SaveSettlement(edit: claimed.edit, outcome: outcome))
        }
        let finished = answered.filter { $0.verdict.map(isFinished) ?? false }.map(\.id)
        if !finished.isEmpty { _ = try? await copy.queue.forgetAnswered(ids: finished) }
        return settlements
    }
}

/// The documents of one working copy.
///
/// Each call to ``document(for:)`` makes a new document, which hears only the answers to its own saves.
public struct MarfaDocuments: ItemDocumentSource {
    let copy: WorkingCopy
    let keeper: any CopyKeeping
    let patience: Duration

    /// - Parameters:
    ///   - keeper: What keeps `copy` in step, and queues and sends every save.
    ///   - patience: How long a save waits for the Marfa to answer before it reports the save as queued.
    public init(copy: WorkingCopy, keeper: any CopyKeeping, patience: Duration = .seconds(5)) {
        self.copy = copy
        self.keeper = keeper
        self.patience = patience
    }

    public func document(for id: String) -> any ItemDocument {
        MarfaDocument(id: id, copy: copy, keeper: keeper, patience: patience)
    }
}

/// The words that say where a save's text went, for the person to read.
enum SaveWords {
    static var kept: String { Words.saveKept.string }
    static var gone: String { withKept(.saveGone) }
    static var notHereYet: String { Words.saveNotHereYet(kept: kept) }
    static var keptItsOwn: String { withKept(.saveKeptItsOwn) }
    static var dead: String { withKept(.saveDead) }
    static var closing: String { withKept(.saveClosing) }
    static var keyChanging: String { withKept(.saveKeyChanging) }

    /// The code the copy and the Marfa give a write larger than the Marfa takes in one request.
    static let overRequestLimit = "over_request_limit"

    static var noAnswer: String { withKept(.saveNoAnswer) }

    static var tooLarge: String { withKept(.saveTooLarge) }

    private static func withKept(_ words: Words) -> String { "\(words.string) \(kept)" }

    static func tooLarge(size: UInt64, limit: UInt64) -> String {
        let format = ByteCountFormatter()
        format.countStyle = .file
        let size = format.string(fromByteCount: Int64(clamping: size))
        let most = format.string(fromByteCount: Int64(clamping: limit))
        return "\(Words.saveTooLarge(size: size, most: most)) \(kept)"
    }

    static func refused(_ refusal: Refusal) -> String { "\(why(refusal)) \(kept)" }

    /// Why the Marfa refused a write, without saying where the text is kept.
    static func why(_ refusal: Refusal) -> String {
        if refusal.trashed { return Words.saveInBin.string }
        if let grant = refusal.grant {
            return Words.saveRefusedGrant(SignOutQuestion.words(for: grant))
        }
        if let field = refusal.fields.first {
            return Words.saveRefusedField(field.field, message: field.message)
        }
        return Words.saveRefusedWhy(refusal.message ?? refusal.reason)
    }

    static func refused(_ error: MarfaError) -> String {
        let why = Connection.reason(for: error).trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = why.isEmpty ? "\(error.fixedText.sentence)." : why.last == "." ? why : "\(why)."
        return "\(Words.saveRefusedError(sentence)) \(kept)"
    }

    /// What became of a write the copy holds back, by why it holds it.
    ///
    /// A write the Marfa refused for a permission the sign-in lacks says which permission; signing in again does not
    /// give it.
    static func blocked(_ reason: BlockedReason, refusal: Refusal? = nil) -> String {
        "\(why(blocked: reason, refusal: refusal)) \(kept)"
    }

    /// Why a write is held back, without saying where the text is kept.
    static func why(blocked reason: BlockedReason, refusal: Refusal? = nil) -> String {
        if let grant = refusal?.grant {
            return Words.saveBlockedGrant(SignOutQuestion.words(for: grant))
        }
        let what =
            switch reason {
            case .credentialRefused: Words.saveBlockedCredentialRefused
            case .keySpent: Words.saveBlockedKeySpent
            case .failingAlone: Words.saveBlockedFailingAlone
            case .ancestorUnavailable: Words.saveBlockedAncestorUnavailable
            case .conflictUnresolved: Words.saveBlockedConflictUnresolved
            case .instanceChanged: Words.saveBlockedInstanceChanged
            case .recordUnread: Words.saveBlockedRecordUnread
            case .serverRestored: Words.saveBlockedServerRestored
            }
        return what.string
    }
}
