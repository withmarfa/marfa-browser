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
///
/// Whoever removes a write's entry stops keeping its answer in the queue. While no settlements are heard, nothing
/// waits for a queued save's answer, so the ledger keeps no entry for it.
final class SettlementLedger: Sendable {
    struct Entry: Sendable {
        var edit: DocumentEdit
        /// The version the editor read, which the edit was based on.
        var readAt: Int64
        /// The item type's names for the fields the edit wrote.
        var fields: PartFields
        /// Where the save stands among this document's saves (`SettlementLedger.nextOrder()`).
        var order: Int64
        /// The idempotency key the write had when it was queued.
        ///
        /// The driver gives a write blocked on a spent key a new
        /// one when it releases it, so a block with this key is the first, and one with another key is a repeat.
        var key: String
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
        /// No settlements are heard, so no one waits for the answer, and the entry is gone.
        case closed
    }

    /// A write the Marfa refused for its size, which stays in the queue with its text.
    private struct Held {
        var edit: DocumentEdit
        var order: Int64
    }

    private struct State {
        var entries: [String: Entry] = [:]
        var listening = 0
        var orders: Int64 = 0
        var sizeHeld: [String: Held] = [:]
        /// The order of the newest save whose text of each part was kept or held for its size.
        var newestTitle: Int64 = 0
        var newestBody: Int64 = 0
    }

    private let state = Mutex(State())

    /// The order of a new save, higher than every earlier save of this document.
    func nextOrder() -> Int64 {
        state.withLock { state in
            state.orders += 1
            return state.orders
        }
    }

    func record(write: String, edit: DocumentEdit, readAt: Int64, fields: PartFields, order: Int64, key: String) {
        state.withLock {
            $0.entries[write] = Entry(edit: edit, readAt: readAt, fields: fields, order: order, key: key)
        }
    }

    /// Marks the save of `write` as told to the editor as queued, unless its answer was already seen or no settlements
    /// are heard.
    func tellQueued(_ write: String) -> Told {
        state.withLock { state in
            guard var entry = state.entries[write] else { return .told }
            if let seen = entry.seen {
                state.entries[write] = nil
                return .answered(seen)
            }
            guard state.listening > 0 else {
                state.entries[write] = nil
                return .closed
            }
            entry.told = true
            state.entries[write] = entry
            return .told
        }
    }

    /// Notes that a settlements stream is heard.
    func listen() {
        state.withLock { $0.listening += 1 }
    }

    /// Notes that a settlements stream ended, and answers the writes of the saves told as queued once none is heard.
    ///
    /// Those saves leave the ledger. A save not told yet removes its own entry.
    func stopListening() -> [String] {
        state.withLock { state in
            state.listening -= 1
            guard state.listening == 0 else { return [] }
            let told = state.entries.filter(\.value.told).keys.sorted()
            for write in told { state.entries[write] = nil }
            return told
        }
    }

    /// Takes the answer to `write`: the entry when the editor was told the save is queued, for the settlements to
    /// report, or `nil` after keeping the answer for the save, which has not told the editor yet.
    @discardableResult
    func noteAnswered(_ write: QueuedWrite) -> Entry? {
        state.withLock { state in
            guard var entry = state.entries[write.id] else { return nil }
            if entry.told {
                state.entries[write.id] = nil
                return entry
            }
            entry.seen = write
            state.entries[write.id] = entry
            return nil
        }
    }

    /// Removes the entry for `write`, and answers it when it was still there.
    func claim(_ write: String) -> Entry? {
        state.withLock { $0.entries.removeValue(forKey: write) }
    }

    var waiting: [String: Entry] {
        state.withLock { $0.entries }
    }

    /// Notes that `write`, the save of `order` that carried `edit`, was refused for its size and stays in the queue.
    func holdForSize(_ write: String, edit: DocumentEdit, order: Int64) {
        state.withLock { $0.sizeHeld[write] = Held(edit: edit, order: order) }
    }

    /// Notes that the save of `order` kept, or held for its size, the text of each part `edit` carries, and answers
    /// the writes held for their size that a newer save has replaced in every part they carry.
    ///
    /// An answer can come after the answer to a newer save, so a save replaces only older ones. Each write answered
    /// stays until ``discarded(_:)``, so a discard that fails is tried again.
    func supersede(by edit: DocumentEdit, order: Int64) -> [String] {
        state.withLock { state in
            if edit.title != nil { state.newestTitle = max(state.newestTitle, order) }
            if edit.body != nil { state.newestBody = max(state.newestBody, order) }
            return state.sizeHeld.filter { _, held in
                (held.edit.title == nil || state.newestTitle > held.order)
                    && (held.edit.body == nil || state.newestBody > held.order)
            }.keys.sorted()
        }
    }

    /// Notes that `write` is out of the queue.
    func discarded(_ write: String) {
        state.withLock { $0.sizeHeld[write] = nil }
    }
}

/// The item type's names for the fields that hold an item's title and body.
struct PartFields: Hashable, Sendable {
    /// `nil` for a type with no title field, which takes no title.
    var title: String?
    var body: String

    init(title: String? = nil, body: String? = nil) {
        self.title = title
        self.body = body ?? "body"
    }
}

/// An ``ItemDocument`` over one item of a working copy.
///
/// It reads the item's title and body by its type's `title_field` and `body_field`, byte for byte. A save sends only the
/// fields that changed, based on the version the editor read, and says where the text went; no outcome drops it.
struct MarfaDocument: ItemDocument, DocumentPresenceReporting {
    let id: String

    let copy: WorkingCopy
    let keeper: any CopyKeeping
    /// The pictures this document attached, by the reference its body names each by.
    let pictures = AttachedPictures()
    private let ledger: SettlementLedger
    private let patience: Duration
    private let keyChangePause: Duration

    init(
        id: String, copy: WorkingCopy, keeper: any CopyKeeping, patience: Duration,
        keyChangePause: Duration = KeyChange.pause, ledger: SettlementLedger = SettlementLedger()
    ) {
        self.id = id
        self.copy = copy
        self.keeper = keeper
        self.ledger = ledger
        self.patience = patience
        self.keyChangePause = keyChangePause
    }

    /// The item as it is now, or `nil` when the copy does not hold it, as after it was deleted.
    ///
    /// Throws ``DataError/notHereYet`` before the copy has the item, and never `hydrationIncomplete`.
    func read() async throws -> ItemText? {
        guard let item = try await held() else { return nil }
        return await Self.text(of: item, in: copy)
    }

    /// Saves `edit`, read at `version`.
    ///
    /// While the copy takes a new sign-in it asks again for up to the document's patience, then holds the edit: the
    /// write was not made, so the text stays with the editor for the next save.
    func save(_ edit: DocumentEdit, readAt version: Int64) async throws -> SaveOutcome {
        guard !edit.isEmpty else { return .saved(version: version) }
        let order = ledger.nextOrder()
        let write: QueuedWrite
        let fields: PartFields
        do {
            switch try await KeyChange.retrying(
                for: patience, pause: keyChangePause, { try await queue(edit, readAt: version, order: order) })
            {
            case .answered(let outcome): return outcome
            case .queued(let queued, let names): (write, fields) = (queued, names)
            }
        } catch MarfaError.keyChanging {
            return .held(UnsentEdit(edit: edit, reason: SaveWords.keyChanging))
        }
        ledger.record(
            write: write.id, edit: edit, readAt: version, fields: fields, order: order, key: write.idempotencyKey)
        await send()
        return await outcome(
            of: write.id, edit: edit, readAt: version, fields: fields, order: order, key: write.idempotencyKey)
    }

    /// What one try to queue a save came to.
    private enum Queuing {
        /// The save ended here, with this outcome.
        case answered(SaveOutcome)
        case queued(QueuedWrite, PartFields)
    }

    /// Reads the item and queues the change, in one try.
    ///
    /// Rethrows `keyChanging`, which comes before the copy does anything, so the try can be made again whole.
    private func queue(_ edit: DocumentEdit, readAt version: Int64, order: Int64) async throws -> Queuing {
        let item: Item
        do {
            guard let held = try await copy.items.get(id) else {
                let reason = try await Self.isInBin(copy: copy, id: id) ? SaveWords.inBin : SaveWords.gone
                return .answered(.refused(UnsentEdit(edit: edit, reason: reason)))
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
            let type = try await copy.catalog.itemType(item.type)
            // A title has no field to go to, so the edit is refused whole and none of its text is dropped.
            if edit.title != nil, type.titleField == nil {
                return .answered(.refused(UnsentEdit(edit: edit, reason: SaveWords.noTitleField)))
            }
            let fields = PartFields(title: type.titleField, body: type.bodyField)
            let change = Self.change(edit, fields: fields, version: version)
            return .queued(
                try await keeper.writeKeepingAnswer { [id] copy in try await copy.items.updateAsRead(id, change) },
                fields)
        } catch let error as MarfaError {
            if case .keyChanging = error { throw error }
            if case .validation(SaveWords.overRequestLimit, _, _, _) = error {
                await Self.discard(ledger.supersede(by: edit, order: order), ledger: ledger, keeper: keeper)
            }
            return .answered(Self.refusedAtQueue(error, edit: edit))
        }
    }

    func updates() -> AsyncStream<ItemText> {
        let (stream, continuation) = AsyncStream<ItemText>.makeStream()
        let copy = copy
        let id = id
        let updates = copy.updates()
        let task = Task {
            // No first read to compare with: a change that lands before it would be taken as the starting text and
            // never reach the editor.
            var last: ItemText?
            for await update in updates {
                guard Self.touches(update, id) || Self.touchesCatalog(update) else { continue }
                guard let item = try? await copy.items.get(id) else { continue }
                let text = await Self.text(of: item, in: copy)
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

    func settlements() -> AsyncStream<SaveSettlement> {
        let (stream, continuation) = AsyncStream<SaveSettlement>.makeStream()
        let (copy, keeper, id, ledger) = (copy, keeper, id, ledger)
        let updates = copy.updates()
        ledger.listen()
        let task = Task {
            for await update in updates {
                guard Self.touchesQueue(update) else { continue }
                for settlement in await Self.answered(copy: copy, keeper: keeper, item: id, ledger: ledger) {
                    continuation.yield(settlement)
                }
            }
            // The editor has gone, so the driver may clear its saves' answers. A refusal stays in the queue.
            let unheard = ledger.stopListening()
            if !unheard.isEmpty {
                // A task of its own, so the editor's cancellation does not stop the clearing.
                await Task { await keeper.stopKeepingAnswers(for: unheard) }.value
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    func presence() -> AsyncStream<DocumentPresence> {
        let (copy, id) = (copy, id)
        return Self.presences(updates: copy.updates(), id: id) { await Self.presence(copy: copy, id: id) }
    }

    /// The presence of item `id` as `read` finds it, once now and again for each update that touches the item or
    /// brings a connection the stream has not seen yet, and told only when it changes.
    static func presences(
        updates: some AsyncSequence<CopyUpdate, Never> & Sendable, id: String,
        read: @escaping @Sendable () async -> DocumentPresence
    ) -> AsyncStream<DocumentPresence> {
        let (stream, continuation) = AsyncStream<DocumentPresence>.makeStream()
        let task = Task {
            var last = await read()
            var connection: CopyConnection?
            continuation.yield(last)
            for await update in updates {
                let changed = update.connection != connection
                connection = update.connection
                guard Self.touches(update, id) || changed else { continue }
                let now = await read()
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

    /// The item's text, and whether its type has a title field, which it takes to be so while the copy does not
    /// hold the type.
    static func text(of item: Item, in copy: WorkingCopy) async -> ItemText {
        let type = try? await copy.catalog.itemType(item.type)
        return ItemText(
            id: item.id, title: item.title, body: item.body, version: item.version, readOnly: item.readOnly,
            hasTitleField: type.map { $0.titleField != nil } ?? true)
    }

    static func presence(copy: WorkingCopy, id: String) async -> DocumentPresence {
        do {
            guard let item = try await copy.items.get(id) else {
                return try await isInBin(copy: copy, id: id) ? .inBin : .gone
            }
            return item.unreadableProperties == nil ? .here : .notHereYet
        } catch let error as MarfaError where error.isHydrationNeeded {
            return .notHereYet
        } catch {
            return .unavailable(reason: Connection.reason(for: error))
        }
    }

    /// Whether the copy holds the item in the Bin, which `get(_:)` answers as it answers an item the copy does not hold.
    private static func isInBin(copy: WorkingCopy, id: String) async throws -> Bool {
        try await copy.items.get([id], includingBin: true).rows.first?.state == .trashed
    }

    private static func touches(_ update: CopyUpdate, _ id: String) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.rows.items.contains(id) || parts.rows.removedItems.contains(id)
        }
    }

    private static func touchesCatalog(_ update: CopyUpdate) -> Bool {
        switch update.reread {
        case .everything: true
        case .parts(let parts): parts.catalog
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
    static func change(_ edit: DocumentEdit, fields: PartFields, version: Int64) -> Edit {
        var properties = JSONObject()
        if let title = edit.title, let field = fields.title { properties[field] = .string(title) }
        if let body = edit.body { properties[fields.body] = .string(body) }
        return Edit(properties: properties, baseVersion: version)
    }

    /// Sends what was written at once rather than after the keeper's short wait, and waits only as long as the editor
    /// should: a Marfa that is slow to answer leaves the save queued, and the send carries on.
    private func send() async {
        let keeper = keeper
        let patience = patience
        _ = await TaskWait.value(of: Task { _ = await keeper.sendNow() }, within: patience, endsWhenCancelled: true)
    }

    /// What became of the save of `write`, from the queue as it is now.
    ///
    /// A write that is answered is reported at once. A queue that cannot be read leaves the save queued, since the
    /// write is already kept. A write that left the queue without an answer was withdrawn or discarded, and is not
    /// reported as saved.
    private func outcome(
        of write: String, edit: DocumentEdit, readAt: Int64, fields: PartFields, order: Int64, key: String
    ) async -> SaveOutcome {
        let queue: [QueuedWrite]
        do {
            queue = try await copy.queue.all()
        } catch {
            return await told(write, edit: edit, readAt: readAt, fields: fields, order: order, key: key)
        }
        guard let queued = queue.first(where: { $0.id == write }) else {
            _ = ledger.claim(write)
            await keeper.stopKeepingAnswers(for: [write])
            return .refused(UnsentEdit(edit: edit, reason: SaveWords.noAnswer))
        }
        guard
            let outcome = Self.outcome(
                of: queued, edit: edit, fields: fields, item: id, readAt: readAt, queuedKey: key)
        else {
            return await told(write, edit: edit, readAt: readAt, fields: fields, order: order, key: key)
        }
        _ = ledger.claim(write)
        await keeper.stopKeepingAnswers(for: [write])
        await Self.supersedeHeld(
            by: queued, edit: edit, order: order, outcome: outcome, ledger: ledger, keeper: keeper)
        return outcome
    }

    /// Tells the editor the save is queued, or reports the answer the settlements saw first.
    private func told(
        _ write: String, edit: DocumentEdit, readAt: Int64, fields: PartFields, order: Int64, key: String
    ) async -> SaveOutcome {
        switch ledger.tellQueued(write) {
        case .told:
            return .queued
        case .closed:
            await keeper.stopKeepingAnswers(for: [write])
            return .queued
        case .answered(let answered):
            await keeper.stopKeepingAnswers(for: [write])
            guard
                let outcome = Self.outcome(
                    of: answered, edit: edit, fields: fields, item: id, readAt: readAt, queuedKey: key)
            else { return .queued }
            await Self.supersedeHeld(
                by: answered, edit: edit, order: order, outcome: outcome, ledger: ledger, keeper: keeper)
            return outcome
        }
    }

    /// What became of a save, from its queued write's verdict and answer, or `nil` while it has none or the driver will
    /// still send the write, as after a sign-in the Marfa did not accept or the first block on a spent key.
    ///
    /// The driver releases a write blocked on a spent key once, which gives it a new idempotency key. A block that
    /// still has `queuedKey` is the first, which the driver releases and sends again. A block with another key came
    /// after that release, so the write stays on this Mac until the person sends it again, and the save is held.
    ///
    /// The version is the one the write's own answer gives. An answer without one falls back to `readAt`, the version
    /// the edit was based on, so the editor never claims a version it did not see. An edit the package moved to a
    /// conflicted copy names that copy as its item, and is reported as kept there whole.
    ///
    /// - Parameter fields: The item type's names for the fields the edit wrote, which the answer names.
    static func outcome(
        of write: QueuedWrite, edit: DocumentEdit, fields: PartFields, item: String, readAt: Int64,
        queuedKey: String
    ) -> SaveOutcome? {
        guard let verdict = write.verdict else { return nil }
        // A write the driver will still send has no verdict yet: it is answered when that send is.
        if case .blocked(let reason, _) = verdict {
            if reason == .keySpent {
                if write.idempotencyKey == queuedKey { return nil }
            } else if HeldWrite.standing(of: write).willSend {
                return nil
            }
        }
        let answered = write.answer?.object?["item"]?.object?["version"]?.integer
        let version = answered ?? readAt
        if let target = write.itemId, target != item {
            switch verdict {
            case .accepted, .merged:
                let names = write.body["properties"]?.object.map { Array($0.keys).sorted() } ?? []
                return .keptAsCopy(copyID: target, fields: names, copied: edit, version: readAt)
            case .conflicted, .refused, .blocked, .dead:
                break
            }
        }
        switch verdict {
        case .accepted:
            return .saved(version: version)
        case .merged(let fields):
            return .merged(version: version, fields: fields)
        case .conflicted(let sibling, let colliding, _):
            guard let sibling else {
                return .refused(UnsentEdit(edit: edit, reason: SaveWords.keptItsOwn))
            }
            guard let answered, let copied = copied(edit, fields: fields, answer: write.answer) else {
                return .keptAsCopy(copyID: sibling, fields: colliding, copied: edit, version: readAt)
            }
            return .keptAsCopy(copyID: sibling, fields: colliding, copied: copied, version: answered)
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

    /// The part of `edit` that went to a conflicted copy, by the strategy the answer gives each colliding field
    /// (`versions/auto-report`), or `nil` when the answer names no field of the edit under `keep_both_copies`.
    ///
    /// A field resolved under `keep_both_copies` keeps the item's value, and the edit's goes to the copy
    /// (`versions/auto-keep-both`). The item takes every other field of the edit.
    static func copied(_ edit: DocumentEdit, fields: PartFields, answer: JSONValue?) -> DocumentEdit? {
        guard let strategy = answer?.object?["conflict_resolution"]?.object?["strategy"]?.object else { return nil }
        func wentToCopy(_ field: String) -> Bool { strategy[field]?.string == keepBothCopies }
        let copied = DocumentEdit(
            title: fields.title.map(wentToCopy) == true ? edit.title : nil,
            body: wentToCopy(fields.body) ? edit.body : nil)
        return copied.isEmpty ? nil : copied
    }

    /// The strategy under which the item keeps its own value and the edit's goes to a conflicted copy.
    static let keepBothCopies = "keep_both_copies"

    /// Whether the Marfa refused `write` for its size, which the copy decided on the device.
    static func isHeldForSize(_ write: QueuedWrite) -> Bool {
        let refusal: Refusal? =
            switch write.verdict {
            case .refused(let refusal)?: refusal
            case .blocked(_, let refusal)?: refusal
            default: nil
            }
        return refusal?.requestLimit != nil || refusal?.code == SaveWords.overRequestLimit
    }

    /// Takes out of the queue the writes held for their size whose text a newer save has taken the place of.
    ///
    /// A save answered, merged or kept as a copy, or held for its size again, holds newer text of the parts an older
    /// held save carried, so that save's text, which the person has since changed, no longer waits in the queue. A
    /// write held for its size after a newer save of its parts was answered goes at once. A save never takes out a
    /// newer one, whatever order the answers come in.
    static func supersedeHeld(
        by write: QueuedWrite, edit: DocumentEdit, order: Int64, outcome: SaveOutcome, ledger: SettlementLedger,
        keeper: any CopyKeeping
    ) async {
        switch outcome {
        case .saved, .merged, .keptAsCopy: break
        case .held where isHeldForSize(write): ledger.holdForSize(write.id, edit: edit, order: order)
        case .held, .queued, .refused: return
        }
        await discard(ledger.supersede(by: edit, order: order), ledger: ledger, keeper: keeper)
    }

    /// Discards each of `writes`.
    ///
    /// One the copy does not take, such as while it closes, stays in the ledger for the next save to try again.
    private static func discard(_ writes: [String], ledger: SettlementLedger, keeper: any CopyKeeping) async {
        for write in writes {
            do {
                if try await keeper.write({ copy in try await copy.queue.discard(write) }) { ledger.discarded(write) }
            } catch MarfaError.notFound {
                ledger.discarded(write)
            } catch {}
        }
    }

    /// What became of a save the copy would not queue.
    ///
    /// A save over the server's request limit is held with its size in words; the copy says the sizes only in its
    /// message. A save made while the copy closes or signs out, outside the sign-out's own save of the text fields, is
    /// held, so its text stays with the editor for that save or the next.
    static func refusedAtQueue(_ error: MarfaError, edit: DocumentEdit) -> SaveOutcome {
        if case .closed = error { return .held(UnsentEdit(edit: edit, reason: SaveWords.closing)) }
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
    /// queue without an answer is reported as not saved. Each save reported here is kept by the keeper no longer.
    static func answered(
        copy: WorkingCopy, keeper: any CopyKeeping, item: String, ledger: SettlementLedger
    ) async -> [SaveSettlement] {
        let waiting = ledger.waiting
        guard !waiting.isEmpty, let queue = try? await copy.queue.all() else { return [] }
        var settlements: [SaveSettlement] = []
        var settled: [String] = []
        for (id, entry) in waiting.sorted(by: { $0.value.order < $1.value.order }) {
            guard let write = queue.first(where: { $0.id == id }) else {
                if entry.told, let claimed = ledger.claim(id) {
                    settled.append(id)
                    settlements.append(
                        SaveSettlement(
                            edit: claimed.edit,
                            outcome: .refused(UnsentEdit(edit: claimed.edit, reason: SaveWords.noAnswer))))
                }
                continue
            }
            guard
                let outcome = outcome(
                    of: write, edit: entry.edit, fields: entry.fields, item: item, readAt: entry.readAt,
                    queuedKey: entry.key),
                let claimed = ledger.noteAnswered(write)
            else { continue }
            settled.append(id)
            settlements.append(SaveSettlement(edit: claimed.edit, outcome: outcome))
            await supersedeHeld(
                by: write, edit: claimed.edit, order: claimed.order, outcome: outcome, ledger: ledger, keeper: keeper)
        }
        if !settled.isEmpty { await keeper.stopKeepingAnswers(for: settled) }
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
    let keyChangePause: Duration

    /// - Parameters:
    ///   - keeper: What keeps `copy` in step, and queues and sends every save.
    ///   - patience: How long a save waits for the Marfa to answer before it reports the save as queued.
    public init(copy: WorkingCopy, keeper: any CopyKeeping, patience: Duration = .seconds(5)) {
        self.init(copy: copy, keeper: keeper, patience: patience, keyChangePause: KeyChange.pause)
    }

    /// - Parameter keyChangePause: How long a save waits before it asks again while the copy takes a new sign-in.
    init(copy: WorkingCopy, keeper: any CopyKeeping, patience: Duration, keyChangePause: Duration) {
        self.copy = copy
        self.keeper = keeper
        self.patience = patience
        self.keyChangePause = keyChangePause
    }

    public func document(for id: String) -> any ItemDocument {
        MarfaDocument(id: id, copy: copy, keeper: keeper, patience: patience, keyChangePause: keyChangePause)
    }
}

/// Why a save was not kept, for the person to read.
///
/// The words never say where the text is: only the editor knows whether a window still holds it, or a file does.
enum SaveWords {
    static var gone: String { Words.saveGone.string }
    static var inBin: String { Words.saveInBin.string }
    static var notHereYet: String { Words.saveNotHereYet.string }
    static var keptItsOwn: String { Words.saveKeptItsOwn.string }
    static var dead: String { Words.saveDead.string }
    static var closing: String { Words.saveClosing.string }
    static var keyChanging: String { Words.saveKeyChanging.string }

    /// The code the copy and the Marfa give a write larger than the Marfa takes in one request.
    static let overRequestLimit = "over_request_limit"

    static var noAnswer: String { Words.saveNoAnswer.string }

    static var noTitleField: String { Words.saveNoTitleField.string }

    static var tooLarge: String { Words.saveTooLarge.string }

    /// - Parameters:
    ///   - size: The request's size in bytes, which counts every byte of the text as sent.
    ///   - limit: The most the Marfa takes in one request, in bytes.
    static func tooLarge(size: UInt64, limit: UInt64) -> String {
        guard size > limit else { return tooLarge }
        let format = ByteCountFormatter()
        format.countStyle = .file
        return Words.saveTooLarge(over: format.string(fromByteCount: Int64(clamping: size - limit)))
    }

    static func refused(_ refusal: Refusal) -> String { HeldReasons.why(refusal) }

    static func refused(_ error: MarfaError) -> String {
        let why = Connection.reason(for: error).trimmingCharacters(in: .whitespacesAndNewlines)
        let sentence = why.isEmpty ? "\(error.fixedText.sentence)." : why.last == "." ? why : "\(why)."
        return Words.saveRefusedError(sentence)
    }

    /// Why the copy holds a write back.
    ///
    /// A write the Marfa refused for a permission the sign-in lacks says which permission; signing in again does not
    /// give it.
    static func blocked(_ reason: BlockedReason, refusal: Refusal? = nil) -> String {
        HeldReasons.why(blocked: reason, refusal: refusal)
    }
}
